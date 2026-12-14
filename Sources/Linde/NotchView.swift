import SwiftUI

private let accent = Color(red: 0.79, green: 0.91, blue: 0.56)
private let secondary = Color(white: 0.67)
private let tile = Color(white: 0.105)

struct NotchView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var state: NotchState
    @ObservedObject var music: MusicPlayback
    var toggle: () -> Void
    var requestAccessibility: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            if state.expanded {
                expandedPage
                    .frame(width: NotchState.expandedWidth, height: state.expandedBodyHeight, alignment: .top)
                    .transition(expandedTransition)
            } else if let indicator = state.indicator {
                levels(indicator)
                    .padding(.horizontal, 22)
                    .frame(height: 51)
                    .padding(.bottom, 7)
                    .transition(.opacity)
            } else if state.trackPreviewProgress > 0, let track = music.track, track.isPlaying {
                trackPreview(track)
            }
        }
        .frame(width: state.surfaceSize.width, height: state.surfaceSize.height, alignment: .top)
        .foregroundStyle(.white)
        .background(.black)
        .clipShape(state.outline)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var expandedPage: some View {
        switch state.page {
        case .dashboard: dashboard
        case .agenda: AgendaPanel(agenda: state.agenda) { state.page = .dashboard }
        case .settings: settings
        case .modules: modulesPage
        case .permissions:
            PermissionsPanel(state: state, agenda: state.agenda, music: music,
                             requestAccessibility: requestAccessibility)
        }
    }

    private var expandedTransition: AnyTransition {
        guard !reduceMotion else { return .identity }
        return .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.1))
                .combined(with: .scale(scale: 0.94, anchor: .top)),
            removal: .opacity.animation(.easeOut(duration: 0.14))
        )
    }

    private var header: some View {
        let track = state.allowsCompactMusic && music.track?.isPlaying == true ? music.track : nil
        let actionLabel = state.expanded ? "Cerrar Linde" : "Abrir Linde"
        return Button(action: toggle) {
            Group {
                if !state.showsHeaderAccessories {
                    Color.clear
                } else if let track {
                    compactMusic(track, artwork: music.artwork)
                } else {
                    HStack(spacing: 4) {
                        headerMark
                        Spacer()
                        if let battery = state.battery {
                            Image(systemName: battery.symbol)
                                .font(.system(size: 13))
                                .foregroundStyle(battery.pluggedIn ? accent : secondary)
                                .symbolEffect(.bounce, value: battery.pluggedIn)
                        }
                    }
                    .padding(.horizontal, state.expanded ? 23 : 12)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: state.headerHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(actionLabel)
        .accessibilityLabel(actionLabel)
        .accessibilityValue(track.map { "\($0.title), \($0.artistLabel)" } ?? "")
    }

    private var headerMark: some View {
        Image(systemName: state.hovering ? "waveform" : "waveform.path")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(state.hovering || state.expanded ? accent : secondary)
            .frame(width: 19)
            .symbolEffect(.bounce, value: state.hovering)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var compactHeaderGap: some View {
        if state.cutoutWidth > 0 {
            Color.clear.frame(width: state.cutoutWidth).accessibilityHidden(true)
        } else {
            Spacer(minLength: 0)
        }
    }

    private func compactMusic(_ track: Track, artwork: AlbumArtwork?) -> some View {
        let travel = reduceMotion ? 0 : state.trackSwipeProgress
        let direction = reduceMotion ? 0 : state.trackSwipeDirection
        let artworkTransition: AnyTransition = direction == 0 ? .identity : .asymmetric(
            insertion: .modifier(
                active: SwipeArtworkPose(travel: -direction, opacity: 0),
                identity: SwipeArtworkPose(travel: 0)
            ),
            removal: .modifier(
                active: SwipeArtworkPose(travel: direction, opacity: 0),
                identity: SwipeArtworkPose(travel: 0)
            )
        )
        return HStack(spacing: 0) {
            ZStack {
                TrackArtwork(artwork: artwork, size: state.compactArtworkSize)
                    .id(track.identity)
                    .transition(artworkTransition)
            }
            .animation(trackSwapAnimation, value: track.identity)
            .modifier(SwipeArtworkPose(travel: travel * 0.65))
            .frame(width: NotchState.compactMusicSideWidth, height: state.headerHeight)
            .clipped()
            compactHeaderGap
            playbackSignal(tint: artwork?.playbackTint ?? accent)
                .offset(x: travel * 5)
                .scaleEffect(1 - abs(travel) * 0.16)
                .frame(width: NotchState.compactMusicSideWidth)
        }
        .frame(width: state.compactMusicWidth)
    }

    private var trackSwapAnimation: Animation? {
        guard !reduceMotion && state.trackSwipeDirection != 0 else { return nil }
        return .spring(duration: 0.34, bounce: 0.14)
    }

    private func trackPreview(_ track: Track) -> some View {
        let progress = state.trackPreviewProgress
        let reveal = min(1, max(0, (progress - 0.15) / 0.85))
        return VStack(alignment: .leading, spacing: 2) {
            Text(track.title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
            Text(track.artistLabel)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(secondary)
        }
        .contentTransition(.opacity)
        .animation(trackSwapAnimation, value: track.identity)
        .offset(x: reduceMotion ? 0 : state.trackSwipeProgress * 6)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 10)
        .background(alignment: .leading) {
            Capsule().fill(accent).frame(width: 2, height: 23)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 5)
        .frame(height: NotchState.trackPreviewHeight)
        .opacity(Double(reveal * reveal))
        .offset(y: -7 * (1 - reveal))
        .blur(radius: 2 * (1 - reveal))
        .frame(height: NotchState.trackPreviewHeight * progress, alignment: .top)
        .clipped()
        .accessibilityHidden(true)
    }

    private func playbackSignal(tint: Color) -> some View {
        Image(systemName: "waveform")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: tint)
            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !reduceMotion)
            .accessibilityHidden(true)
    }

    private var dashboard: some View {
        VStack(alignment: .leading, spacing: 9) {
            MusicTile(music: state.music)
            CalendarTile(agenda: state.agenda) { state.page = .agenda }
            HStack(spacing: 8) {
                if let indicator = state.indicator {
                    levels(indicator)
                } else if let battery = state.battery {
                    Label("\(battery.percent) %", systemImage: battery.symbol)
                        .foregroundStyle(battery.pluggedIn ? accent : secondary)
                        .accessibilityLabel("Batería al \(battery.percent) por ciento")
                    if battery.pluggedIn {
                        Text(battery.charging ? "Cargando" : "Conectado")
                            .foregroundStyle(secondary)
                    }
                }
                Spacer(minLength: 4)
                Button {
                    state.page = .settings
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13))
                        .frame(width: 27, height: 25)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(secondary)
                .help("Ajustes de Linde")
                .accessibilityLabel("Ajustes de Linde")
            }
            .font(.system(size: 11, weight: .medium))
            .frame(height: 25)
            .padding(.horizontal, 3)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                state.page = .dashboard
            } label: {
                Label("Ajustes de Linde", systemImage: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Volver al panel")

            VStack(alignment: .leading, spacing: 13) {
                Toggle("Abrir al iniciar sesión", isOn: $state.opensAtLogin)
                Divider()
                Toggle("Toque háptico al pasar", isOn: $state.haptics)
                Divider()
                Toggle("Abrir al pasar el cursor", isOn: $state.expandOnHover)
                Divider()
                Toggle("Gestos del trackpad", isOn: $state.trackpadGestures)
                    .help("Sobre el notch, desliza dos dedos a la derecha para pasar de canción y a la izquierda para volver a la anterior")
                Divider()
                Toggle("Mostrar solo los avisos de Linde", isOn: $state.replacesSystemIndicators)
                    .help("Sustituye los avisos de volumen y brillo al usar las teclas del Mac")
                if state.levelKeyStatus == .permissionRequired {
                    Button("Autorizar las teclas de volumen y brillo", action: requestAccessibility)
                        .buttonStyle(.plain)
                        .foregroundStyle(accent)
                } else if state.levelKeyStatus == .unavailable {
                    Text("El control de las teclas no está disponible en esta sesión")
                        .font(.system(size: 11))
                        .foregroundStyle(secondary)
                }
            }
            .font(.system(size: 13))
            .toggleStyle(NotchSwitch())
            .padding(14)
            .background(tile, in: RoundedRectangle(cornerRadius: 15))

            HStack {
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Label("Salir de Linde", systemImage: "power")
                }
                Spacer()
                Button {
                    state.page = .modules
                } label: {
                    Label("Módulos", systemImage: "square.grid.2x2")
                }
                Spacer()
                Button {
                    state.page = .permissions
                } label: {
                    Label("Permisos", systemImage: "hand.raised")
                }
            }
            .font(.system(size: 12, weight: .medium))
            .buttonStyle(.plain)
            .foregroundStyle(secondary)
        }
        .padding(.horizontal, 19)
        .padding(.top, 8)
    }

    private var modulesPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                state.page = .settings
            } label: {
                Label("Módulos", systemImage: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 20)).foregroundStyle(accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Cajón de iconos").font(.system(size: 14, weight: .semibold))
                        Text("Organiza la barra de menús.")
                            .font(.system(size: 11)).foregroundStyle(secondary)
                    }
                    Spacer()
                    Toggle("Cajón de iconos", isOn: $state.menuDrawerEnabled)
                        .labelsHidden().toggleStyle(NotchSwitch())
                }
                Divider()
                Text("Añade un icono independiente junto a los controles del sistema, fuera del notch. Desactivarlo restaura la barra y libera sus recursos.")
                    .font(.system(size: 12)).foregroundStyle(secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .background(tile, in: RoundedRectangle(cornerRadius: 15))
            Text("Los módulos son opcionales y no modifican el funcionamiento del notch.")
                .font(.system(size: 11)).foregroundStyle(secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 19)
        .padding(.top, 8)
    }

    private func levels(_ indicator: LevelIndicator) -> some View {
        HStack(spacing: 9) {
            Image(systemName: indicator.symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(accent)
                .symbolEffect(.bounce, value: indicator.charging)
                .accessibilityHidden(true)
            if indicator.charging || indicator.percent == nil || indicator.replacesCompactMusic {
                Text(indicator.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                    .fixedSize()
            }
            if let percent = indicator.percent, indicator.replacesCompactMusic {
                LevelSegments(percent: percent)
                    .accessibilityElement()
                    .accessibilityLabel(indicator.title)
                    .accessibilityValue("\(percent) %")
            } else if let percent = indicator.percent {
                Gauge(value: Double(percent), in: 0...100) {
                    EmptyView()
                }
                .gaugeStyle(.linearCapacity)
                .tint(accent)
                .labelsHidden()
                .accessibilityLabel(indicator.title)
                Text("\(percent) %")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(secondary)
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct LevelSegments: View {
    let percent: Int

    var body: some View {
        // Quarter steps match the fine adjustment (⌥⇧) and hide the rounding of the percentage.
        let level = (Double(percent) / 100 * 64).rounded() / 4
        HStack(spacing: 2) {
            ForEach(0..<16, id: \.self) { index in
                let shape = RoundedRectangle(cornerRadius: 1.5)
                shape.fill(.white.opacity(0.16))
                    .overlay {
                        shape.fill(accent)
                            .scaleEffect(x: min(1, max(0, level - Double(index))), anchor: .leading)
                    }
            }
        }
        .frame(height: 6)
    }
}

private struct PermissionsPanel: View {
    @ObservedObject var state: NotchState
    @ObservedObject var agenda: Agenda
    @ObservedObject var music: MusicPlayback
    let requestAccessibility: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(state.onboarded ? "Permisos" : "Te presentamos Linde")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Text("Elige qué ver en el notch. Puedes cambiarlo en Ajustes.")
                    .font(.system(size: 11))
                    .foregroundStyle(secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 7) {
                row("accessibility", "Volumen, brillo y concentración",
                    "macOS lo llama Accesibilidad.", granted: state.accessibilityGranted) {
                    smallButton("Activar", action: requestAccessibility)
                }
                row("calendar", "Calendario", calendarDetail, granted: agenda.access == .available) {
                    if agenda.access == .requestable {
                        smallButton("Conectar") { agenda.request() }.disabled(agenda.requesting)
                    }
                }
                row("music.note", "Música", musicDetail, granted: !music.enabled.isEmpty) {
                    ForEach(music.players, id: \.self) { player in
                        smallButton(player.title) { music.connect(player) }
                            .accessibilityLabel("Conectar \(player.title)")
                            .disabled(music.pendingPlayer != nil)
                    }
                }
            }

            Button {
                state.onboarded = true
                state.page = .dashboard
            } label: {
                Text(state.onboarded ? "Listo" : "Empezar")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 30)
                    .background(accent, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 19)
        .padding(.top, 6)
    }

    private var calendarDetail: String {
        agenda.access == .restricted
            ? "Actívalo en Privacidad y seguridad → Calendarios."
            : "Tus próximos eventos."
    }

    private var musicDetail: String {
        if let message = music.permissionMessage { return message }
        return music.players.isEmpty && music.enabled.isEmpty
            ? "Abre Música o Spotify para conectarla."
            : "La canción que suena y sus controles."
    }

    private func row<Action: View>(_ symbol: String, _ title: String, _ detail: String, granted: Bool,
                                   @ViewBuilder action: () -> Action) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(accent)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            if granted {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(accent)
                    .accessibilityLabel("Activado")
            } else {
                action()
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 54)
        .background(tile, in: RoundedRectangle(cornerRadius: 13))
        .accessibilityElement(children: .contain)
    }
}

private struct NotchSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { configuration.isOn.toggle() }
        } label: {
            HStack {
                configuration.label
                Spacer()
                Capsule()
                    .fill(configuration.isOn ? accent : Color(white: 0.27))
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(configuration.isOn ? .black : Color(white: 0.84))
                            .padding(3)
                    }
                    .frame(width: 34, height: 19)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? [.isToggle, .isSelected] : .isToggle)
        .accessibilityRemoveTraits(.isButton)
        .accessibilityValue(configuration.isOn ? "Activado" : "Desactivado")
    }
}

private struct MusicTile: View {
    @ObservedObject var music: MusicPlayback

    var body: some View {
        if let track = music.track {
            nowPlaying(track)
        } else {
            connectionTile
        }
    }

    private var availablePlayers: [Player] { music.players.filter { !music.enabled.contains($0) } }

    private func nowPlaying(_ track: Track) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18)
        let artwork = music.artwork
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 13) {
                TrackArtwork(artwork: artwork, size: 78)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top, spacing: 5) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.system(size: 18, weight: .semibold, design: .rounded))
                                .lineLimit(1)
                                .help(track.title)
                            Text(track.artistLabel)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(secondary)
                                .lineLimit(1)
                                .help(track.artistLabel)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if !availablePlayers.isEmpty { connectionMenu }
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 6) {
                        skipButton(.previous, "backward.end.fill", "Canción anterior")
                        Button { music.control(.toggle) } label: {
                            Label(track.isPlaying ? "Pausar" : "Reproducir",
                                  systemImage: track.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 12)
                                .frame(height: 27)
                                .background(accent, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        skipButton(.next, "forward.end.fill", "Canción siguiente")
                    }
                }
                .frame(height: 74)
            }
            if let duration = track.duration, let position = track.position {
                PlaybackTimeline(duration: duration, position: position, tint: artwork?.playbackTint ?? accent)
            }
        }
        .padding(12)
        .frame(height: 69 + NotchState.expandedMusicExtraHeight)
        .background(shape.fill(Color(red: 0.095, green: 0.108, blue: 0.092)))
        .overlay { shape.strokeBorder(.white.opacity(0.08)) }
    }

    private var connectionTile: some View {
        HStack(spacing: 11) {
            TrackArtwork(artwork: nil, size: 46)
            VStack(alignment: .leading, spacing: 5) {
                Text(music.permissionMessage == nil ? "Música" : "Permiso de música pendiente")
                    .font(.system(size: 14, weight: .semibold))
                    .help(music.permissionMessage ?? "Música de Apple y Spotify")
                if !availablePlayers.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(availablePlayers, id: \.self) { player in
                            smallButton(player.title) { music.connect(player) }
                                .accessibilityLabel("Conectar \(player.title)")
                                .disabled(music.pendingPlayer != nil)
                        }
                    }
                } else {
                    Text(music.players.isEmpty ? "Abre Música o Spotify" : "Pon una canción")
                        .font(.system(size: 11))
                        .foregroundStyle(secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(height: 69)
        .background(tile, in: RoundedRectangle(cornerRadius: 15))
    }

    private var connectionMenu: some View {
        Menu {
            ForEach(availablePlayers, id: \.self) { player in
                Button("Conectar \(player.title)") { music.connect(player) }
                    .disabled(music.pendingPlayer != nil)
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 22)
        .help(music.permissionMessage ?? "Conectar otra app de música")
        .accessibilityLabel("Conectar otra app de música")
    }

    private func skipButton(_ command: PlaybackCommand, _ icon: String, _ title: String) -> some View {
        Button {
            music.control(command)
        } label: {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 28, height: 27)
                .background(.white.opacity(0.09), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}

private struct PlaybackTimeline: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let duration: TimeInterval
    let position: PlaybackPosition
    let tint: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let elapsed = min(position.elapsed(), duration)
            let elapsedLabel = label(elapsed)
            let durationLabel = label(duration)
            VStack(spacing: 4) {
                GeometryReader { geometry in
                    Capsule().fill(.white.opacity(0.12))
                        .overlay(alignment: .leading) {
                            Capsule().fill(tint).frame(width: geometry.size.width * elapsed / duration)
                        }
                }
                .frame(height: 4)
                HStack {
                    Text(elapsedLabel).foregroundStyle(tint)
                    Spacer()
                    Text(durationLabel).foregroundStyle(secondary)
                }
                .font(.system(size: 10, weight: .medium, design: .monospaced))
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: tint)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Progreso de reproducción")
            .accessibilityValue("\(elapsedLabel) de \(durationLabel)")
        }
    }

    private func label(_ value: TimeInterval) -> String {
        let seconds = Int(value)
        let minutes = seconds / 60
        let remainder = seconds % 60
        if minutes >= 60 { return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, remainder) }
        return String(format: "%d:%02d", minutes, remainder)
    }
}

private struct SwipeArtworkPose: ViewModifier, Animatable {
    var travel: CGFloat
    var opacity: Double = 1

    var animatableData: AnimatablePair<CGFloat, Double> {
        get { AnimatablePair(travel, opacity) }
        set {
            travel = newValue.first
            opacity = newValue.second
        }
    }

    func body(content: Content) -> some View {
        content
            .scaleEffect(1 - min(1, abs(travel)) * 0.16)
            .rotation3DEffect(.degrees(-travel * 32), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .opacity(opacity)
            .offset(x: travel * 18)
    }
}

private extension AlbumArtwork {
    var playbackTint: Color { tint.map { Color(cgColor: $0) } ?? accent }
}

private struct TrackArtwork: View {
    let artwork: AlbumArtwork?
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size > 30 ? 8 : 4)
        ZStack {
            if let artwork {
                Image(decorative: artwork.image, scale: 1).resizable().scaledToFill()
            } else {
                shape.fill(accent.opacity(0.13))
                Image(systemName: "music.note")
                    .foregroundStyle(accent)
                    .font(.system(size: size > 30 ? 18 : 10, weight: .medium))
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .accessibilityHidden(true)
    }
}

private struct CalendarTile: View {
    @ObservedObject var agenda: Agenda
    let openAgenda: () -> Void

    var body: some View {
        if agenda.access == .available {
            Button(action: openAgenda) { content }
                .buttonStyle(.plain)
                .help("Ver agenda de siete días")
        } else {
            content
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                tileLabel("Calendario", "calendar")
                Spacer()
                if agenda.access == .available {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(secondary)
                        .accessibilityHidden(true)
                }
            }
            if agenda.access == .available {
                if let event = agenda.next {
                    Text(event.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .help(event.title)
                    Text(event.time)
                        .font(.system(size: 10))
                        .foregroundStyle(secondary)
                        .lineLimit(1)
                } else {
                    Text("Sin eventos próximos")
                        .font(.system(size: 11))
                        .foregroundStyle(secondary)
                }
            } else {
                calendarAccessNotice(agenda)
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 76)
        .background(tile, in: RoundedRectangle(cornerRadius: 15))
        .contentShape(RoundedRectangle(cornerRadius: 15))
    }
}

private struct AgendaPanel: View {
    @ObservedObject var agenda: Agenda
    let goBack: () -> Void
    private let spanish = Locale(identifier: "es_ES")

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: goBack) {
                Label("Agenda", systemImage: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Volver al panel")

            if agenda.access != .available {
                calendarAccessNotice(agenda)
            } else if let selected = agenda.days.first(where: { $0.date == agenda.selectedDate }) ?? agenda.days.first {
                HStack(spacing: 5) {
                    ForEach(agenda.days) { day in
                        dayButton(day, selected: day.date == selected.date)
                    }
                }

                Text(dayLabel(selected.date))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(secondary)
                    .accessibilityAddTraits(.isHeader)

                if selected.events.isEmpty {
                    Text("No hay eventos")
                        .font(.system(size: 12))
                        .foregroundStyle(secondary)
                } else {
                    eventList(selected)
                        .id(selected.date)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 19)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    private func dayButton(_ day: CalendarDay, selected: Bool) -> some View {
        Button {
            agenda.selectedDate = day.date
        } label: {
            VStack(spacing: 3) {
                Text(day.date.formatted(.dateTime.weekday(.abbreviated).locale(spanish)))
                    .font(.system(size: 10, weight: .medium))
                Text(day.date.formatted(.dateTime.day().locale(spanish)))
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                Circle()
                    .fill(day.events.isEmpty ? .clear : (selected ? .black : accent))
                    .frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .foregroundStyle(selected ? .black : .white)
            .background(selected ? accent : tile, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dayLabel(day.date))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(day.events.count == 1 ? "1 evento" : "\(day.events.count) eventos")
    }

    private func dayLabel(_ day: Date) -> String {
        let date = day.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(spanish))
        return Calendar.current.isDateInToday(day) ? "Hoy, \(date)" : date.prefix(1).uppercased() + date.dropFirst()
    }

    private func eventList(_ day: CalendarDay) -> some View {
        ViewThatFits(in: .vertical) {
            VStack(spacing: 5) { eventRows(day) }
            ScrollView {
                LazyVStack(spacing: 5) { eventRows(day) }
            }
        }
    }

    private func eventRows(_ day: CalendarDay) -> some View {
        ForEach(day.events.indices, id: \.self) { index in
            let event = day.events[index]
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(event.hours(on: day.date))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(accent)
                    .frame(width: 89, alignment: .leading)
                Text(event.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(2)
                    .help(event.title)
                Spacer(minLength: 0)
            }
            .padding(9)
            .background(tile, in: RoundedRectangle(cornerRadius: 9))
            .accessibilityElement(children: .combine)
        }
    }
}

@ViewBuilder private func calendarAccessNotice(_ agenda: Agenda) -> some View {
    if agenda.access == .requestable {
        smallButton(agenda.requesting ? "Solicitando…" : "Conectar Calendario") { agenda.request() }
            .disabled(agenda.requesting)
    } else if agenda.access == .restricted {
        Text("Activa el permiso en Ajustes del Sistema")
            .font(.system(size: 11))
            .foregroundStyle(secondary)
            .lineLimit(2)
    }
}

private func tileLabel(_ title: String, _ symbol: String) -> some View {
    Label(title, systemImage: symbol)
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(secondary)
}

private func smallButton(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(accent)
            .padding(.horizontal, 7)
            .frame(height: 19)
            .background(accent.opacity(0.12), in: Capsule())
            .contentShape(Capsule())
    }
    .buttonStyle(.plain)
}
