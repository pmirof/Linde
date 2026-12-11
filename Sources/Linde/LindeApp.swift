import AppKit
import Combine
import CoreGraphics
import SwiftUI

private final class NotchPanel: NSPanel {
    var handleScroll: ((NSEvent) -> Bool)?
    var handleClick: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, handleScroll?(event) == true { return }
        if event.type == .leftMouseDown || event.type == .leftMouseUp,
           handleClick?(event) == true { return }
        super.sendEvent(event)
    }
}

private final class NotchHostingView: NSHostingView<NotchView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Keeps the host at a fixed size, centered at the top, so resizing the window never moves its content.
private final class NotchContentView: NSView {
    private let host: NSView

    init(host: NSView) {
        self.host = host
        super.init(frame: .zero)
        addSubview(host)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        let size = NSSize(width: 480, height: 400)
        host.frame = NSRect(x: (bounds.width - size.width) / 2, y: bounds.height - size.height,
                            width: size.width, height: size.height)
    }
}

private struct NotchPlacement {
    let screen: NSScreen
    let displayID: CGDirectDisplayID
    let screenFrame: NSRect
    let center: CGFloat
    let headerHeight: CGFloat
    let cutoutWidth: CGFloat

    init(screen: NSScreen) {
        self.screen = screen
        displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? CGMainDisplayID()
        screenFrame = screen.frame
        let notch = screen.safeAreaInsets.top
        headerHeight = notch > 0 ? notch + 6 : 29
        if notch > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let gap = max(0, screen.frame.width - left.width - right.width)
            cutoutWidth = gap
            center = screen.frame.minX + left.width + gap / 2
        } else {
            cutoutWidth = notch > 0 ? 194 : 0
            center = screen.frame.midX
        }
    }

    var menuBarBand: CGRect {
        let height = max(NSStatusBar.system.thickness, screen.safeAreaInsets.top,
                         screenFrame.maxY - screen.visibleFrame.maxY)
        return CGRect(x: screenFrame.minX, y: screenFrame.maxY - height, width: screenFrame.width, height: height)
    }

    func frame(width: CGFloat, height: CGFloat) -> NSRect {
        // Window origins are whole points: widen instead of rounding so every size shares the same center.
        let origin = (center - width / 2).rounded(.down)
        let width = min(screenFrame.width, 2 * (center - origin))
        let x = min(max(origin, screenFrame.minX), screenFrame.maxX - width)
        return NSRect(x: x, y: screenFrame.maxY - height, width: width, height: height)
    }
}

@main
final class LindeApp: NSObject, NSApplicationDelegate {
    private let state = NotchState()
    private let brightness = DisplayBrightness()
    private let levelKeys = SystemLevelKeys()
    private var panel: NotchPanel?
    private var placement: NotchPlacement?
    /// Where the visible surface ends up; the window may be larger while it animates.
    private var surfaceFrame = NSRect.zero
    private var surfaceAnchor = NotchAnchor.screenTop
    private var resizeID = 0
    private var resizing = false
    private var statusItem: NSStatusItem?
    private var polling: Timer?
    private var observations: Set<AnyCancellable> = []
    private var outsideMonitor: Any?
    private var keyMonitor: Any?
    private var handleHoverStarted: TimeInterval?
    private var artworkHoverStarted: TimeInterval?
    private var leftPanel: TimeInterval?
    private var pinned = false
    private var suppressUntilExit = false
    private var notchPress: (point: NSPoint, opensPanel: Bool)?
    private var swipe = NotchSwipe()
    private var nextMusic: TimeInterval = 0
    private var nextBattery: TimeInterval = 0
    private var nextCalendar: TimeInterval = 0
    private var nextMenuBarCheck: TimeInterval = 0
    private var menuBarLayout: MenuBarLayout?
    private var occupiedMenuBarFrames: [CGRect]?
    private var checkingMenuBar = false
    private var focusActive: Bool?
    private var indicatorExpires: TimeInterval = 0
    private var notificationExpires: TimeInterval = 0
    private var nextDemoNotification = 0
    private var trackSwipeExpires: TimeInterval = 0
    private var trackPreviewExpires: TimeInterval = 0
    private var trackPreviewMotion: TrackPreviewMotion?
    private var trackPreviewTimer: Timer?

    static func main() {
        let app = NSApplication.shared
        let delegate = LindeApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        createPanel()
        createMenu()
        findDisplay()
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary)
        state.music.$track
            .removeDuplicates { previous, current in
                previous?.identity == current?.identity && previous?.isPlaying == current?.isPlaying
            }
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.playbackDidChange() }
            .store(in: &observations)
        state.$page.dropFirst().removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.layoutPanel(animation: Self.openAnimation) }
            .store(in: &observations)
        state.$replacesSystemIndicators.dropFirst().removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshLevelKeys() }
            .store(in: &observations)
        levelKeys.adjust = { [weak self] key, step in self?.adjustLevel(key, step: step) ?? false }

        NotificationCenter.default.addObserver(
            self, selector: #selector(findDisplay), name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.checkMenuBar() }
            .store(in: &observations)
        let monitoredEvents: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .scrollWheel]
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: monitoredEvents) { [weak self] event in
            guard let self else { return }
            switch event.type {
            case .scrollWheel:
                _ = self.handleScroll(event, fromPanel: false)
                return
            case .leftMouseDown, .leftMouseUp:
                // The system menu bar can receive a click over the visible notch.
                if self.handleClick(event, fromPanel: false) || event.type == .leftMouseUp { return }
            default:
                break
            }
            guard self.state.expanded,
                  !self.state.containsSurface(NSEvent.mouseLocation, in: self.surfaceFrame),
                  self.statusItem?.button?.window?.frame.contains(NSEvent.mouseLocation) != true,
                  !self.state.agenda.requesting, self.state.music.pendingPlayer == nil else { return }
            self.setExpanded(false)
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 53, self.state.expanded else { return event }
            self.setExpanded(false)
            return nil
        }

        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.poll() }
        timer.tolerance = 0.01
        RunLoop.main.add(timer, forMode: .common)
        polling = timer
        poll()
    }

    func applicationWillTerminate(_ notification: Notification) {
        polling?.invalidate()
        trackPreviewTimer?.invalidate()
        levelKeys.stop()
        observations.removeAll()
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        NotificationCenter.default.removeObserver(self)
    }

    private func createPanel() {
        let panel = NotchPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true
        )
        panel.title = "Linde"
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        panel.setAccessibilityLabel("Linde")
        panel.handleScroll = { [weak self] in self?.handleScroll($0, fromPanel: true) ?? false }
        panel.handleClick = { [weak self] in self?.handleClick($0, fromPanel: true) ?? false }
        let host = NotchHostingView(rootView: NotchView(
            state: state, music: state.music,
            toggle: { [weak self] in self?.toggleFromNotch() },
            requestLevelKeyAccess: { [weak self] in self?.requestLevelKeyAccess() },
            simulateNotification: { [weak self] in self?.simulateNotification() }
        ))
        host.sizingOptions = []
        panel.contentView = NotchContentView(host: host)
        self.panel = panel
    }

    private func createMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "waveform.path", accessibilityDescription: "Linde")
        item.button?.toolTip = "Linde"
        let menu = NSMenu()
        for (title, action, key) in [
            ("Abrir Linde", #selector(openDashboard), ""),
            ("Simular notificación", #selector(simulateNotification), ""),
            ("Ajustes de Linde", #selector(openSettings), ","),
            ("Salir de Linde", #selector(quit), "q")
        ] {
            if key == "q" { menu.addItem(.separator()) }
            let option = NSMenuItem(title: title, action: action, keyEquivalent: key)
            option.target = self
            menu.addItem(option)
        }
        item.menu = menu
        statusItem = item
    }

    @objc private func findDisplay() {
        let screens = NSScreen.screens
        let screen = screens.first { $0.safeAreaInsets.top > 0 } ?? screens.first { screen in
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
            return CGDisplayIsBuiltin(id) != 0
        } ?? NSScreen.main ?? screens.first
        guard let screen else {
            placement = nil
            nextMenuBarCheck = 0
            panel?.orderOut(nil)
            return
        }
        let newPlacement = NotchPlacement(screen: screen)
        placement = newPlacement
        state.headerHeight = newPlacement.headerHeight
        state.cutoutWidth = newPlacement.cutoutWidth
        nextMenuBarCheck = 0
        layoutPanel()
    }

    private func checkMenuBar() {
        nextMenuBarCheck = ProcessInfo.processInfo.systemUptime + 1.25
        let currentLayout: MenuBarLayout?
        if let placement, let primary = NSScreen.screens.first,
           let processID = NSWorkspace.shared.frontmostApplication?.processIdentifier {
            currentLayout = MenuBarLayout(processID: processID, band: placement.menuBarBand,
                                          primaryScreenTop: primary.frame.maxY)
        } else {
            currentLayout = nil
        }

        // Switching apps keeps the previous frames until the new ones arrive, so the notch doesn't flicker.
        if menuBarLayout?.band != currentLayout?.band {
            menuBarLayout = currentLayout
            occupiedMenuBarFrames = nil
            layoutPanel()
        } else {
            menuBarLayout = currentLayout
        }
        guard let currentLayout, !checkingMenuBar else { return }
        let systemMenuHosts = ["com.apple.controlcenter", "com.apple.systemuiserver", "com.apple.menubaragent"]
        let apps = NSWorkspace.shared.runningApplications
        let menuHosts = apps.filter { systemMenuHosts.contains($0.bundleIdentifier?.lowercased() ?? "") }
            .map(\.processIdentifier)
        let statusProcesses = apps
            .filter { $0.activationPolicy != .prohibited || menuHosts.contains($0.processIdentifier) }
            .map(\.processIdentifier)
            .sorted()
        checkingMenuBar = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let focus = FocusMode.isActive(menuBarHosts: menuHosts)
            let frames = currentLayout.occupiedFrames(statusProcesses: statusProcesses)
            DispatchQueue.main.async {
                guard let self else { return }
                self.checkingMenuBar = false
                if let focus { self.updateFocus(focus) }
                guard self.menuBarLayout == currentLayout else {
                    self.nextMenuBarCheck = 0
                    return
                }
                if self.occupiedMenuBarFrames != frames {
                    self.occupiedMenuBarFrames = frames
                    self.layoutPanel(animation: Self.closeAnimation)
                }
            }
        }
    }

    private func updateFocus(_ active: Bool) {
        if active, focusActive == false {
            show(LevelIndicator(title: "Concentración activada", symbol: "moon.fill", percent: nil),
                 at: ProcessInfo.processInfo.systemUptime)
        }
        focusActive = active
    }

    private static let openAnimation = Animation.spring(duration: 0.36, bounce: 0)
    private static let closeAnimation = Animation.spring(duration: 0.28, bounce: 0)

    private func layoutPanel(animation: Animation? = nil) {
        guard let panel, let placement else { return }
        let compactWidth = state.compactMusicWidth
        let showingMusic = state.allowsCompactMusic && state.music.track?.isPlaying == true
        let hasIndicator = state.indicator != nil
        var width = compactWidth
        let bodyHeight: CGFloat
        if state.expanded {
            width = NotchState.expandedWidth
            bodyHeight = state.expandedBodyHeight
        } else if state.notificationBanner != nil && !hasIndicator {
            width = max(328, compactWidth)
            bodyHeight = NotchState.notificationHeight
        } else if hasIndicator {
            width = max(300, compactWidth)
            bodyHeight = 58
        } else if showingMusic {
            let progress = state.trackPreviewProgress
            width += max(0, 244 - compactWidth) * min(1, progress)
            bodyHeight = NotchState.trackPreviewHeight * progress
        } else {
            bodyHeight = 0
        }

        let bar = placement.menuBarBand
        let occupied = menuBarLayout?.band == bar ? occupiedMenuBarFrames : nil
        let intended = placement.frame(width: width, height: placement.headerHeight + bodyHeight)
        // Open or showing a notice, the panel stays on the notch line even if it briefly covers menus.
        let showsBody = state.expanded || hasIndicator || state.notificationBanner != nil
        let anchor = showsBody && placement.cutoutWidth > 0
            ? .screenTop
            : MenuBarLayout.anchor(for: intended, cameraWidth: placement.cutoutWidth, relativeTo: bar, occupied: occupied)
        var level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        var headerHeight = placement.headerHeight
        if case .cameraOnly(let barHeight) = anchor {
            headerHeight = max(headerHeight, barHeight + 6)
            let progress = showingMusic ? min(1, state.trackPreviewProgress) : 0
            width = placement.cutoutWidth + max(0, 244 - placement.cutoutWidth) * progress
            if width > placement.cutoutWidth { level = .floating }
        }
        var frame = placement.frame(width: width, height: headerHeight + bodyHeight)
        if anchor == .belowMenuBar { frame.origin.y += bar.minY - frame.maxY - 2 }
        if state.headerHeight != headerHeight { state.headerHeight = headerHeight }
        if panel.level != level { panel.level = level }
        resizeSurface(of: panel, to: frame, anchor: anchor, animation: animation)
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func resizeSurface(of panel: NotchPanel, to frame: NSRect, anchor: NotchAnchor, animation: Animation?) {
        surfaceAnchor = anchor
        let unchanged = state.surfaceSize == frame.size && surfaceFrame == frame
        if unchanged && resizing { return }
        let keepsTop = panel.frame.maxY == frame.maxY
        surfaceFrame = frame
        resizeID += 1
        guard !unchanged, let animation, keepsTop, panel.isVisible,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            resizing = false
            if state.anchor != anchor { state.anchor = anchor }
            if state.surfaceSize != frame.size { state.surfaceSize = frame.size }
            if panel.frame != frame { panel.setFrame(frame, display: true) }
            return
        }
        let id = resizeID
        resizing = true
        // The shape only leaves the notch line once it has finished shrinking.
        if anchor == .screenTop, state.anchor != anchor { state.anchor = anchor }
        panel.setFrame(panel.frame.union(frame), display: true)
        withAnimation(animation, completionCriteria: .removed) {
            state.surfaceSize = frame.size
        } completion: { [weak self, weak panel] in
            guard let self, let panel, self.resizeID == id else { return }
            self.resizing = false
            if self.state.anchor != self.surfaceAnchor { self.state.anchor = self.surfaceAnchor }
            panel.setFrame(self.surfaceFrame, display: true)
        }
    }

    private func toggleFromNotch() {
        if !state.expanded, state.indicator == nil, state.notificationBanner != nil {
            state.page = .activity
        }
        setExpanded(!state.expanded, pin: true)
    }

    private func handleClick(_ event: NSEvent, fromPanel: Bool) -> Bool {
        guard let panel, panel.isVisible else {
            notchPress = nil
            return false
        }
        let point = fromPanel ? panel.convertPoint(toScreen: event.locationInWindow)
            : event.cgEvent?.unflippedLocation ?? NSEvent.mouseLocation
        return handleNotchPress(event.type, at: point, in: surfaceFrame)
    }

    private func handleNotchPress(_ type: NSEvent.EventType, at point: NSPoint, in frame: NSRect) -> Bool {
        let inside = state.containsClick(point, in: frame)
        if type == .leftMouseDown {
            notchPress = inside ? (point, !state.expanded) : nil
            return inside
        }
        guard type == .leftMouseUp, let press = notchPress else { return false }
        notchPress = nil
        if inside, press.opensPanel != state.expanded,
           hypot(point.x - press.point.x, point.y - press.point.y) <= 6 {
            toggleFromNotch()
        }
        return true
    }

    private func handleScroll(_ event: NSEvent, fromPanel: Bool) -> Bool {
        guard let panel, panel.isVisible, state.trackpadGestures,
              state.expanded || state.indicator?.replacesCompactMusic != true else {
            swipe = NotchSwipe()
            return false
        }
        guard event.hasPreciseScrollingDeltas else { return false }
        let header = headerFrame.insetBy(dx: 0, dy: -1)
        let point = event.cgEvent?.unflippedLocation ?? NSEvent.mouseLocation
        let gestureArea = fromPanel && state.trackPreviewProgress > 0 ? surfaceFrame.union(header) : header
        guard let update = swipe.update(
            phase: event.phase, momentum: event.momentumPhase,
            delta: CGPoint(x: event.scrollingDeltaX, y: event.scrollingDeltaY),
            inverted: event.isDirectionInvertedFromDevice,
            overNotch: gestureArea.contains(point) && state.containsClick(point, in: surfaceFrame)
        ) else { return false }

        let canSwipeTrack = state.allowsCompactMusic && state.music.track?.isPlaying == true
        let direction: NotchSwipe.Direction
        switch update {
        case .horizontal(let progress):
            if canSwipeTrack && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
               state.trackSwipeProgress != progress {
                state.trackSwipeProgress = progress
            }
            return false
        case .finished:
            settleTrackSwipe()
            return false
        case .recognized(let recognized):
            direction = recognized
        }

        switch direction {
        case .down where !state.expanded:
            setExpanded(true, pin: true)
        case .up where state.expanded && !state.agenda.requesting && state.music.pendingPlayer == nil:
            setExpanded(false)
        case .left, .right:
            guard canSwipeTrack else { return false }
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                state.trackSwipeDirection = direction == .right ? 1 : -1
                trackSwipeExpires = ProcessInfo.processInfo.systemUptime + 1.25
            }
            state.music.control(direction == .right ? .next : .previous)
            settleTrackSwipe()
        default:
            return false
        }
        if state.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        return true
    }

    @objc private func openDashboard() {
        state.page = .dashboard
        setExpanded(true, pin: true)
    }

    @objc private func openSettings() {
        state.page = .settings
        setExpanded(true, pin: true)
    }

    @objc private func simulateNotification() {
        let examples = DemoNotification.Source.allCases
        let notification = DemoNotification(source: examples[nextDemoNotification])
        nextDemoNotification = (nextDemoNotification + 1) % examples.count
        if state.expanded { setExpanded(false) }
        artworkHoverStarted = nil
        stopTrackPreview()
        state.addNotification(notification)
        notificationExpires = ProcessInfo.processInfo.systemUptime + 4.5
        let animation: Animation? = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeOut(duration: 0.22)
        withAnimation(animation) { state.notificationBanner = notification }
        layoutPanel(animation: animation)
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func setExpanded(_ expanded: Bool, pin: Bool = false) {
        notchPress = nil
        pinned = expanded && pin
        leftPanel = nil
        trackPreviewExpires = 0
        artworkHoverStarted = nil
        stopTrackPreview()
        clearTrackSwipe()
        if expanded {
            state.notificationBanner = nil
        } else {
            suppressUntilExit = state.hovering
            state.page = .dashboard
        }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let animation = reduceMotion ? nil : (expanded ? Self.openAnimation : Self.closeAnimation)
        withAnimation(animation) { state.expanded = expanded }
        layoutPanel(animation: animation)
        if expanded {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.state.expanded else { return }
                self.state.music.refresh()
                self.state.agenda.refresh()
            }
        }
    }

    private func poll() {
        let now = ProcessInfo.processInfo.systemUptime
        if now >= nextMenuBarCheck { checkMenuBar() }
        if now >= nextBattery {
            nextBattery = now + 1
            updateBattery(at: now)
            refreshLevelKeys()
        }
        if now >= nextMusic {
            nextMusic = now + (state.expanded ? 1 : 3)
            state.music.refresh()
        }
        if now >= nextCalendar {
            nextCalendar = now + 60
            state.agenda.refresh()
        }
        if state.indicator != nil && now >= indicatorExpires {
            withAnimation(.easeOut(duration: 0.15)) { state.indicator = nil }
            layoutPanel(animation: .easeOut(duration: 0.15))
        }
        if state.notificationBanner != nil && now >= notificationExpires {
            withAnimation(Self.closeAnimation) { state.notificationBanner = nil }
            layoutPanel(animation: Self.closeAnimation)
        }
        if !state.trackpadGestures || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            clearTrackSwipe()
        } else if state.trackSwipeDirection != 0 && now >= trackSwipeExpires {
            state.trackSwipeDirection = 0
        }
        updateHover(at: now)
        updateTrackPreview(at: now)
    }

    private func playbackDidChange() {
        let now = ProcessInfo.processInfo.systemUptime
        let isPlaying = state.music.track?.isPlaying == true
        if !isPlaying {
            artworkHoverStarted = nil
            clearTrackSwipe()
        }
        trackPreviewExpires = !state.expanded && isPlaying ? now + 2 : 0
        updateTrackPreview(at: now)
        layoutPanel(animation: state.expanded ? Self.openAnimation : nil)
    }

    private func settleTrackSwipe() {
        guard state.trackSwipeProgress != 0 else { return }
        withAnimation(.spring(duration: 0.30, bounce: 0.23)) { state.trackSwipeProgress = 0 }
    }

    private func clearTrackSwipe() {
        if state.trackSwipeProgress != 0 { state.trackSwipeProgress = 0 }
        if state.trackSwipeDirection != 0 { state.trackSwipeDirection = 0 }
    }

    private var canShowTrackPreview: Bool {
        state.allowsCompactMusic && state.music.track?.isPlaying == true
            && state.indicator == nil && state.notificationBanner == nil
    }

    private func updateTrackPreview(at now: TimeInterval) {
        let hoverPreview = artworkHoverStarted.map { now - $0 >= 0.30 } ?? false
        let canShow = canShowTrackPreview
        let target: CGFloat = canShow && (now < trackPreviewExpires || hoverPreview) ? 1 : 0
        guard target != (trackPreviewMotion?.target ?? state.trackPreviewProgress) else { return }

        if !canShow || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            stopTrackPreview(at: target)
            layoutPanel()
            return
        }

        trackPreviewMotion = TrackPreviewMotion(from: state.trackPreviewProgress, target: target, started: now)
        guard trackPreviewTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.advanceTrackPreview() }
        timer.tolerance = 0.002
        RunLoop.main.add(timer, forMode: .common)
        trackPreviewTimer = timer
    }

    private func advanceTrackPreview() {
        guard let motion = trackPreviewMotion else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if motion.isFinished(at: now) {
            stopTrackPreview(at: motion.target)
        } else {
            state.trackPreviewProgress = motion.progress(at: now)
        }
        layoutPanel()
    }

    private func stopTrackPreview(at progress: CGFloat = 0) {
        trackPreviewMotion = nil
        trackPreviewTimer?.invalidate()
        trackPreviewTimer = nil
        if state.trackPreviewProgress != progress { state.trackPreviewProgress = progress }
    }

    private func updateHover(at now: TimeInterval) {
        guard let panel, panel.isVisible else {
            artworkHoverStarted = nil
            handleHoverStarted = nil
            return
        }
        let pointer = NSEvent.mouseLocation
        let header = headerFrame
        // The extra point includes the screen's top boundary where the cursor stops.
        let inHandle = header.insetBy(dx: 0, dy: -1).contains(pointer) && state.containsClick(pointer, in: surfaceFrame)
        let overArtwork = canShowTrackPreview && state.showsHeaderAccessories
            && state.compactArtworkFrame(in: header).contains(pointer)
        if state.hovering != inHandle {
            state.hovering = inHandle
            if inHandle {
                if state.haptics {
                    NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                }
            } else {
                suppressUntilExit = false
            }
        }

        if overArtwork && !suppressUntilExit {
            artworkHoverStarted = artworkHoverStarted ?? now
        } else {
            artworkHoverStarted = nil
        }
        if inHandle && !overArtwork {
            handleHoverStarted = handleHoverStarted ?? now
        } else {
            handleHoverStarted = nil
        }
        if !state.expanded, state.expandOnHover, !suppressUntilExit, notchPress == nil, state.notificationBanner == nil,
           let handleHoverStarted, now - handleHoverStarted >= 0.17 {
            setExpanded(true)
        }
        guard state.expanded, !pinned else { return }
        if surfaceFrame.insetBy(dx: -8, dy: -8).contains(pointer) || state.agenda.requesting || state.music.pendingPlayer != nil {
            leftPanel = nil
        } else if let leftPanel, now - leftPanel >= 0.32 {
            setExpanded(false)
        } else if leftPanel == nil {
            leftPanel = now
        }
    }

    private var headerFrame: NSRect {
        NSRect(x: surfaceFrame.minX, y: surfaceFrame.maxY - state.headerHeight,
               width: surfaceFrame.width, height: state.headerHeight)
    }

    private func requestLevelKeyAccess() {
        _ = CGRequestPostEventAccess()
        refreshLevelKeys()
    }

    private func refreshLevelKeys() {
        let status: NotchState.LevelKeyStatus
        if !state.replacesSystemIndicators {
            levelKeys.stop()
            status = .off
        } else if !CGPreflightPostEventAccess() {
            levelKeys.stop()
            status = .permissionRequired
        } else {
            if !levelKeys.isActive { levelKeys.start() }
            status = levelKeys.isActive ? .active : .unavailable
        }
        if state.levelKeyStatus != status { state.levelKeyStatus = status }
    }

    private func adjustLevel(_ key: SystemLevelKey, step: Float) -> Bool {
        guard state.replacesSystemIndicators, let placement, panel?.isVisible == true else { return false }
        let indicator: LevelIndicator
        switch key {
        case .brightnessUp, .brightnessDown:
            guard placement.screenFrame.contains(NSEvent.mouseLocation),
                  let percent = brightness.adjust(by: key == .brightnessUp ? step : -step, for: placement.displayID)
            else { return false }
            indicator = LevelIndicator(title: "Brillo", symbol: "sun.max.fill", percent: percent,
                                       replacesCompactMusic: true)
        case .volumeUp, .volumeDown, .mute:
            let adjustment: SoundStatus.Adjustment = key == .mute ? .mute : .volume(key == .volumeUp ? step : -step)
            guard let sound = SoundStatus.adjust(adjustment) else { return false }
            indicator = LevelIndicator(title: "Volumen", symbol: sound.symbol, percent: sound.muted ? 0 : sound.percent,
                                       replacesCompactMusic: true)
        }
        DispatchQueue.main.async { [weak self] in
            self?.show(indicator, at: ProcessInfo.processInfo.systemUptime)
        }
        return true
    }

    private func updateBattery(at now: TimeInterval) {
        let reading = BatteryStatus.read()
        if let reading, reading.pluggedIn, state.battery?.pluggedIn == false {
            show(LevelIndicator(title: "Cargador conectado", symbol: "bolt.fill", percent: reading.percent, charging: true), at: now)
        }
        if state.battery != reading { state.battery = reading }
    }

    private func show(_ indicator: LevelIndicator, at now: TimeInterval) {
        indicatorExpires = now + (indicator.replacesCompactMusic ? 1.65 : 2.8)
        if indicator.replacesCompactMusic {
            trackPreviewExpires = 0
            clearTrackSwipe()
        }
        if state.indicator != indicator {
            artworkHoverStarted = nil
            stopTrackPreview()
            withAnimation(.easeOut(duration: 0.18)) { state.indicator = indicator }
            layoutPanel(animation: .easeOut(duration: 0.18))
        }
    }
}
