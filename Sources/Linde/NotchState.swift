import AppKit
import EventKit
import SwiftUI

struct LevelIndicator: Equatable {
    let title: String
    let symbol: String
    let percent: Int?
    var charging = false
    var replacesCompactMusic = false
}

struct DemoNotification: Equatable, Identifiable {
    enum Source: String, CaseIterable {
        case chatGPT = "ChatGPT"
        case claude = "Claude"
        case calendar = "Calendario"

        var title: String {
            switch self {
            case .chatGPT: "Respuesta lista"
            case .claude: "Tarea terminada"
            case .calendar: "Evento en 10 minutos"
            }
        }

        var message: String {
            switch self {
            case .chatGPT: "Tu resumen está preparado."
            case .claude: "Ha terminado la revisión de Linde."
            case .calendar: "Reunión de equipo"
            }
        }

        var symbol: String {
            switch self {
            case .chatGPT: "bubble.left"
            case .claude: "checkmark.circle"
            case .calendar: "calendar"
            }
        }
    }

    let id = UUID()
    let source: Source
    let date = Date()
}

struct CalendarEntry: Equatable {
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool

    private static let spanish = Locale(identifier: "es_ES")

    var time: String {
        let calendar = Calendar.current
        let date = start.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(Self.spanish))
        let dayLabel = calendar.isDateInToday(start) ? "Hoy" : calendar.isDateInTomorrow(start) ? "Mañana" : date
        if allDay { return "\(dayLabel) · Todo el día" }
        return "\(dayLabel) · \(hour(start))"
    }

    func hours(on day: Date) -> String {
        if allDay { return "Todo el día" }
        let calendar = Calendar.current
        let startsToday = calendar.isDate(start, inSameDayAs: day)
        let endsToday = calendar.isDate(end, inSameDayAs: day)
        if startsToday && endsToday && start < end { return "\(hour(start)) – \(hour(end))" }
        if startsToday { return hour(start) }
        if endsToday { return "Hasta \(hour(end))" }
        return "En curso"
    }

    private func hour(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute().locale(Self.spanish))
    }
}

struct CalendarDay: Equatable, Identifiable {
    let date: Date
    let events: [CalendarEntry]
    var id: Date { date }

    static func upcoming(from date: Date, events: [CalendarEntry], calendar: Calendar) -> [CalendarDay] {
        (0..<7).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: date),
                  let interval = calendar.dateInterval(of: .day, for: day) else { return nil }
            let entries = events.filter { event in
                event.start < interval.end && (event.start >= interval.start || event.end > interval.start)
            }
            return CalendarDay(date: interval.start, events: entries)
        }
    }
}

final class Agenda: ObservableObject {
    enum Access { case available, requestable, restricted }

    @Published private(set) var access = Access.requestable
    @Published private(set) var next: CalendarEntry?
    @Published private(set) var days: [CalendarDay] = []
    @Published var selectedDate: Date?
    @Published private(set) var requesting = false
    private let store = EKEventStore()
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in self?.refresh() }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func refresh() {
        let status = EKEventStore.authorizationStatus(for: .event)
        let access: Access
        switch status {
        case .fullAccess: access = .available
        case .notDetermined, .writeOnly: access = .requestable
        default: access = .restricted
        }
        if self.access != access { self.access = access }
        guard access == .available else {
            if next != nil { next = nil }
            if !days.isEmpty { days = [] }
            if selectedDate != nil { selectedDate = nil }
            return
        }
        let now = Date()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let until = calendar.date(byAdding: .month, value: 3, to: now) ?? now
        let predicate = store.predicateForEvents(withStart: today, end: until, calendars: nil)
        let events = store.events(matching: predicate)
            .filter { $0.status != .canceled }
            .sorted { $0.startDate < $1.startDate }
            .map {
                CalendarEntry(title: $0.title ?? "Evento", start: $0.startDate, end: $0.endDate, allDay: $0.isAllDay)
            }
        let upcoming = events.first { $0.start >= now }
        if next != upcoming { next = upcoming }
        let week = CalendarDay.upcoming(from: today, events: events, calendar: calendar)
        if days != week { days = week }
    }

    func request() {
        guard access == .requestable, !requesting else { return }
        requesting = true
        store.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.requesting = false
                self?.refresh()
            }
        }
    }
}

struct TrackPreviewMotion {
    let from: CGFloat
    let target: CGFloat
    let started: TimeInterval

    private var duration: TimeInterval { target == 1 ? 0.34 : 0.21 }

    func progress(at time: TimeInterval) -> CGFloat {
        let fraction = CGFloat(min(1, max(0, (time - started) / duration)))
        guard fraction < 1 else { return target }
        let eased: CGFloat
        if target == 1, from < target {
            let remaining = 1 - fraction
            eased = 1 - 2.25 * remaining * remaining * remaining + 1.25 * remaining * remaining
        } else {
            eased = fraction * fraction * (3 - 2 * fraction)
        }
        return from + (target - from) * eased
    }

    func isFinished(at time: TimeInterval) -> Bool { time >= started + duration }
}

final class NotchState: ObservableObject {
    enum LevelKeyStatus { case off, permissionRequired, unavailable, active }
    enum Page { case dashboard, agenda, activity, settings }

    static let compactMusicSideWidth: CGFloat = 44
    static let compactMusicWidthWithoutCutout: CGFloat = 128
    static let trackPreviewHeight: CGFloat = 49
    static let notificationHeight: CGFloat = 77
    static let expandedMusicExtraHeight: CGFloat = 75
    static let expandedWidth: CGFloat = 414

    @Published var expanded = false
    @Published var hovering = false
    @Published var page = Page.dashboard
    @Published var headerHeight: CGFloat = 38
    @Published var cutoutWidth: CGFloat = 0
    @Published var surfaceSize = CGSize.zero
    @Published var anchor = NotchAnchor.screenTop
    @Published var battery: BatteryStatus?
    @Published var indicator: LevelIndicator?
    @Published var notificationBanner: DemoNotification?
    @Published private(set) var notifications: [DemoNotification] = []
    @Published var trackPreviewProgress: CGFloat = 0
    @Published var trackSwipeProgress: CGFloat = 0
    @Published var trackSwipeDirection: CGFloat = 0
    @Published var expandOnHover = UserDefaults.standard.bool(forKey: "expandOnHover") {
        didSet { UserDefaults.standard.set(expandOnHover, forKey: "expandOnHover") }
    }
    @Published var haptics = UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true {
        didSet { UserDefaults.standard.set(haptics, forKey: "haptics") }
    }
    @Published var trackpadGestures = UserDefaults.standard.object(forKey: "trackpadGestures") as? Bool ?? true {
        didSet { UserDefaults.standard.set(trackpadGestures, forKey: "trackpadGestures") }
    }
    @Published var replacesSystemIndicators = UserDefaults.standard.object(forKey: "replacesSystemIndicators") as? Bool ?? true {
        didSet { UserDefaults.standard.set(replacesSystemIndicators, forKey: "replacesSystemIndicators") }
    }
    @Published var levelKeyStatus = LevelKeyStatus.off

    var allowsCompactMusic: Bool { !expanded && indicator?.replacesCompactMusic != true }
    var compactArtworkSize: CGFloat { cutoutWidth > 0 ? 24 : 20 }
    var compactMusicWidth: CGFloat {
        cutoutWidth > 0 ? cutoutWidth + 2 * Self.compactMusicSideWidth : Self.compactMusicWidthWithoutCutout
    }

    var expandedBodyHeight: CGFloat {
        switch page {
        case .dashboard: 204 + (music.track == nil ? 0 : Self.expandedMusicExtraHeight)
        case .agenda: 302
        case .activity: 285
        case .settings: 303
        }
    }

    var showsHeaderAccessories: Bool {
        if case .cameraOnly = anchor { return false }
        return true
    }

    var outline: NotchOutline {
        let radius: CGFloat = expanded ? 25 : 16 + 4 * min(1, trackPreviewProgress)
        return NotchOutline(anchor: anchor, cutoutWidth: cutoutWidth, bottomRadius: radius)
    }

    func containsClick(_ point: CGPoint, in frame: CGRect) -> Bool {
        guard !expanded || point.y >= frame.maxY - headerHeight else { return false }
        return containsSurface(point, in: frame)
    }

    func containsSurface(_ point: CGPoint, in frame: CGRect) -> Bool {
        let local = CGPoint(x: point.x - frame.minX, y: frame.maxY - point.y)
        guard local.y >= -1 else { return false }
        let visiblePoint = CGPoint(x: local.x, y: max(0, local.y))
        let outlineBounds = CGRect(origin: .zero, size: frame.size)
        return outline.path(in: outlineBounds).contains(visiblePoint)
    }

    func compactArtworkFrame(in header: CGRect) -> CGRect {
        let centerX = header.midX - (compactMusicWidth - Self.compactMusicSideWidth) / 2
        let size = compactArtworkSize
        return CGRect(x: centerX - size / 2, y: header.midY - size / 2, width: size, height: size)
    }

    func addNotification(_ notification: DemoNotification) {
        notifications = [notification] + Array(notifications.prefix(7))
    }

    let music = MusicPlayback()
    let agenda = Agenda()
}

struct NotchOutline: Shape {
    let anchor: NotchAnchor
    let cutoutWidth: CGFloat
    var bottomRadius: CGFloat

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        if case .cameraOnly(let barHeight) = anchor, cutoutWidth + 2 < rect.width, barHeight < rect.height {
            let body = CGRect(x: rect.minX, y: rect.minY + barHeight,
                              width: rect.width, height: rect.height - barHeight)
            let stem = CGRect(x: rect.midX - cutoutWidth / 2, y: rect.minY,
                              width: cutoutWidth, height: barHeight + 1)
            return roundedBody(topRadius: 10).path(in: body).union(Path(stem))
        }
        return roundedBody(topRadius: anchor == .belowMenuBar ? 10 : 0).path(in: rect)
    }

    private func roundedBody(topRadius: CGFloat) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: topRadius, bottomLeadingRadius: bottomRadius,
                               bottomTrailingRadius: bottomRadius, topTrailingRadius: topRadius)
    }
}
