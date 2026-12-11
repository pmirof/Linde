import AppKit
import Carbon

enum Player: String, CaseIterable {
    case appleMusic
    case spotify

    var title: String { self == .appleMusic ? "Música" : "Spotify" }
    var bundleID: String { self == .appleMusic ? "com.apple.Music" : "com.spotify.client" }
    var eventClass: String { self == .appleMusic ? "hook" : "spfy" }
    var identifierProperty: String { self == .appleMusic ? "pPIS" : "ID  " }

    var processID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .first(where: { !$0.isTerminated && $0.isFinishedLaunching })?.processIdentifier
    }
}

enum PlaybackCommand: String {
    case previous = "Prev"
    case toggle = "PlPs"
    case next = "Next"
}

struct PlaybackPosition: Equatable {
    let seconds: TimeInterval
    let sampledWhilePlayingAt: TimeInterval?

    init?(seconds: TimeInterval?, isPlaying: Bool, uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return nil }
        self.seconds = seconds
        sampledWhilePlayingAt = isPlaying ? uptime : nil
    }

    func elapsed(at uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        seconds + (sampledWhilePlayingAt.map { max(0, uptime - $0) } ?? 0)
    }
}

struct Track: Equatable {
    struct Identity: Hashable {
        let player: Player
        let identifier: String
        let title: String
        let artist: String
    }

    let player: Player
    let identifier: String
    let title: String
    let artist: String
    let artwork: AlbumArtwork.Source?
    let duration: TimeInterval?
    var position: PlaybackPosition?
    var isPlaying: Bool

    var identity: Identity {
        Identity(player: player, identifier: identifier, title: title, artist: artist)
    }

    var artistLabel: String { artist.isEmpty ? player.title : artist }
}

private func eventCode(_ value: String) -> UInt32 {
    value.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
}

private struct PlayerConnection {
    let player: Player
    let pid: pid_t

    func requestPermission() -> OSStatus {
        let target = NSAppleEventDescriptor(processIdentifier: pid)
        guard let descriptor = target.aeDesc else { return OSStatus(paramErr) }
        return AEDeterminePermissionToAutomateTarget(
            descriptor, AEEventClass(typeWildCard), AEEventID(typeWildCard), true
        )
    }

    func read(previous: Track?) -> Track? {
        guard let state = property("pPlS")?.enumCodeValue, state != eventCode("kPSS") else { return nil }
        let isPlaying = state == eventCode("kPSP")
        let current = object("prop", keyForm: "prop", key: NSAppleEventDescriptor(typeCode: eventCode("pTrk")))
        let identifier = property(player.identifierProperty, of: current)?.stringValue
        if let identifier, !identifier.isEmpty, var previous, previous.identifier == identifier {
            previous.isPlaying = isPlaying
            previous.position = readPosition(isPlaying: isPlaying)
            return previous
        }
        guard let title = property("pnam", of: current)?.stringValue, !title.isEmpty else { return nil }
        let artist = property("pArt", of: current)?.stringValue ?? ""
        let duration = (property("pDur", of: current)?.doubleValue)
            .flatMap { duration -> TimeInterval? in
                // Spotify returns milliseconds for duration and seconds for position.
                let seconds = player == .spotify ? duration / 1_000 : duration
                return seconds.isFinite && seconds > 0 && seconds <= Double(Int32.max) ? seconds : nil
            }
        var artworkSource: AlbumArtwork.Source?
        if player == .appleMusic {
            let artwork = object("cArt", keyForm: "indx", key: NSAppleEventDescriptor(int32: 1), of: current)
            let raw = property("pRaw", of: artwork)
            if raw?.descriptorType != typeNull, let data = raw?.data, data.count <= 8_000_000 {
                artworkSource = .data(data)
            }
        } else if let address = property("aUrl", of: current)?.stringValue,
                  let url = URL(string: address), url.scheme == "https" {
            artworkSource = .url(url)
        }
        return Track(
            player: player, identifier: identifier ?? "", title: title, artist: artist,
            artwork: artworkSource, duration: duration,
            position: readPosition(isPlaying: isPlaying), isPlaying: isPlaying
        )
    }

    private func readPosition(isPlaying: Bool) -> PlaybackPosition? {
        PlaybackPosition(seconds: property("pPos")?.doubleValue, isPlaying: isPlaying)
    }

    func run(_ command: PlaybackCommand) {
        _ = send(eventClass: player.eventClass, eventID: command.rawValue)
    }

    private func property(_ name: String, of container: NSAppleEventDescriptor? = nil) -> NSAppleEventDescriptor? {
        let property = object("prop", keyForm: "prop", key: NSAppleEventDescriptor(typeCode: eventCode(name)), of: container)
        return send(eventClass: "core", eventID: "getd", directObject: property)
    }

    private func object(
        _ type: String, keyForm: String, key: NSAppleEventDescriptor, of container: NSAppleEventDescriptor? = nil
    ) -> NSAppleEventDescriptor? {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: eventCode(type)), forKeyword: eventCode("want"))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: eventCode(keyForm)), forKeyword: eventCode("form"))
        record.setDescriptor(key, forKeyword: eventCode("seld"))
        record.setDescriptor(container ?? .null(), forKeyword: eventCode("from"))
        return record.coerce(toDescriptorType: typeObjectSpecifier)
    }

    private func send(
        eventClass: String, eventID: String, directObject: NSAppleEventDescriptor? = nil
    ) -> NSAppleEventDescriptor? {
        let event = NSAppleEventDescriptor(
            eventClass: eventCode(eventClass), eventID: eventCode(eventID),
            targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
        )
        if let directObject { event.setParam(directObject, forKeyword: keyDirectObject) }
        guard let reply = try? event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 1),
              (reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value ?? 0) == 0 else { return nil }
        return reply.paramDescriptor(forKeyword: keyDirectObject)
    }
}

final class MusicPlayback: ObservableObject {
    @Published private(set) var track: Track?
    @Published private(set) var artwork: AlbumArtwork?
    @Published private(set) var players: [Player] = []
    @Published private(set) var pendingPlayer: Player?
    @Published private(set) var permissionMessage: String?

    private(set) var enabled: Set<Player>
    private let queue = DispatchQueue(label: "local.linde.notch.playback", qos: .utility)
    private var artworkTask: Task<Void, Never>?
    private var reading = false
    private var candidates: [Player: Track] = [:]
    private var processIDs: [Player: pid_t] = [:]

    init() {
        enabled = Set((UserDefaults.standard.stringArray(forKey: "enabledPlayers") ?? []).compactMap(Player.init))
    }

    deinit { artworkTask?.cancel() }

    func refresh() {
        let running = Player.allCases.filter { $0.processID != nil }
        if players != running { players = running }
        guard !reading, pendingPlayer == nil else { return }
        let active = running.filter { enabled.contains($0) }.compactMap { player in
            player.processID.map { PlayerConnection(player: player, pid: $0) }
        }
        guard !active.isEmpty else {
            candidates = [:]
            processIDs = [:]
            selectTrack(nil)
            return
        }

        reading = true
        let oldTracks = candidates
        let oldProcesses = processIDs
        queue.async {
            let tracks = active.compactMap { connection in
                let player = connection.player
                let previous = oldProcesses[player] == connection.pid ? oldTracks[player] : nil
                return connection.read(previous: previous)
            }
            DispatchQueue.main.async {
                self.reading = false
                self.candidates = Dictionary(uniqueKeysWithValues: tracks.map { ($0.player, $0) })
                self.processIDs = Dictionary(uniqueKeysWithValues: active.map { ($0.player, $0.pid) })
                let current = self.track.flatMap { self.candidates[$0.player] }
                let selected = current?.isPlaying == true ? current : tracks.first(where: \.isPlaying) ?? current ?? tracks.first
                self.selectTrack(selected)
            }
        }
    }

    private func selectTrack(_ selected: Track?) {
        guard track != selected else { return }
        let changedArtwork = track?.artwork != selected?.artwork
        track = selected
        guard changedArtwork else { return }

        artworkTask?.cancel()
        if artwork != nil { artwork = nil }
        artworkTask = selected?.artwork.map { source in
            Task { @MainActor [weak self] in
                let result = await AlbumArtwork.load(source)
                if !Task.isCancelled { self?.artwork = result }
            }
        }
    }

    func connect(_ player: Player) {
        guard pendingPlayer == nil, let pid = player.processID else { return }
        let connection = PlayerConnection(player: player, pid: pid)
        pendingPlayer = player
        permissionMessage = nil
        queue.async {
            let result = connection.requestPermission()
            DispatchQueue.main.async {
                self.pendingPlayer = nil
                if result == noErr {
                    self.enabled.insert(player)
                    UserDefaults.standard.set(self.enabled.map(\.rawValue), forKey: "enabledPlayers")
                    self.refresh()
                } else {
                    self.permissionMessage = "Permite el acceso a \(player.title) en Privacidad y seguridad → Automatización."
                }
            }
        }
    }

    func control(_ command: PlaybackCommand) {
        guard let player = track?.player, let pid = player.processID else { return }
        let connection = PlayerConnection(player: player, pid: pid)
        queue.async {
            connection.run(command)
            DispatchQueue.main.async { self.refresh() }
        }
    }
}
