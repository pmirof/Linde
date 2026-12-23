import AppKit
import ApplicationServices
import Carbon.HIToolbox
import SwiftUI

/// Icons dragged (⌘ + drag) to the left of the divider live in the drawer. Hiding it removes them
/// from the menu bar (macOS 27) or widens the divider to push them off screen (earlier).
/// macOS 27 reorders the bar when icons hide and reappear, so there the drawer is a stored list
/// of apps that only changes when an icon is dropped on one side of the divider.
final class MenuDrawerModule: NSObject, LindeModule, ObservableObject, NSPopoverDelegate {
    let id = "menuDrawer"
    @Published private(set) var items: [DrawerItem] = []
    @Published private(set) var trusted = false
    @Published private(set) var loading = false
    @Published private(set) var collapsed = false
    @Published private(set) var message: String?
    @Published private(set) var showsGuide = !UserDefaults.standard.bool(forKey: "modules.menuDrawer.guideSeen")
    @Published var autoAdd = UserDefaults.standard.bool(forKey: "modules.menuDrawer.autoAdd") {
        didSet { UserDefaults.standard.set(autoAdd, forKey: "modules.menuDrawer.autoAdd") }
    }

    private var trigger: NSStatusItem?
    private var separator: NSStatusItem?
    private var popover: NSPopover?
    private var timer: Timer?
    private var monitor: Any?
    private var scanGeneration = 0
    private var operationGeneration = 0
    private var dividerX: CGFloat?
    private var peeking = false
    private var draggingInBar = false
    private var rehideOnClick = false
    private var installing = false
    private var draggedBundle: String?
    private let storeKey = "modules.menuDrawer.bundles"
    @Published private var stored = Set(UserDefaults.standard.stringArray(forKey: "modules.menuDrawer.bundles") ?? [])
    /// Apps ever seen with a menu bar icon, so that only genuinely new ones go to the drawer.
    private let seenKey = "modules.menuDrawer.seen"
    private lazy var seen = Set(UserDefaults.standard.stringArray(forKey: seenKey) ?? [])
    private var hotKey: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    private let visibility = DrawerVisibility27()
    private var knownBundles = Set<String>()
    private var appsObservation: NSKeyValueObservation?
    private let worker = DispatchQueue(label: "local.linde.drawer", qos: .userInitiated)

    /// macOS 27 ignores the allow list for apps outside /Applications and would hide Linde too.
    var needsInstall: Bool {
        if #available(macOS 27, *) { return !Bundle.main.bundlePath.hasPrefix("/Applications/") }
        return false
    }

    /// Before macOS 27 the drawer is whatever sits left of the divider, so only the bar can change it.
    var editableInPanel: Bool {
        if #available(macOS 27, *) { return true }
        return false
    }

    var drawer: [DrawerItem] {
        // macOS 27 hides whole apps, and its own icons cannot be hidden this way.
        if #available(macOS 27, *) { return items.filter { stored.contains($0.bundle) && !$0.bundle.hasPrefix("com.apple.") } }
        guard let dividerX else { return [] }
        return items.filter { ($0.x ?? .infinity) < dividerX }
    }

    func start() {
        guard trigger == nil else { return }
        // A genuine status item, independent of Linde's notch and existing status menu.
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "Linde.MenuDrawer.Trigger"
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        item.button?.toolTip = "Cajón de iconos de Linde (⌃⌥C)"
        trigger = item
        updateIcon()
        // Created after the trigger so that, on first launch, macOS places it right beside it.
        let divider = NSStatusBar.system.statusItem(withLength: 12)
        divider.autosaveName = "Linde.MenuDrawer.Divider"
        divider.button?.title = "|"
        divider.button?.toolTip = "Mantén ⌘ y arrastra iconos a la izquierda para guardarlos en el cajón"
        divider.button?.target = self
        divider.button?.action = #selector(hideNow)
        separator = divider
        let panel = NSPopover()
        panel.behavior = .transient
        panel.contentSize = NSSize(width: 350, height: 390)
        panel.contentViewController = NSHostingController(rootView: MenuDrawerView(module: self))
        panel.delegate = self
        popover = panel
        trusted = AXIsProcessTrusted()
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .leftMouseDown, .leftMouseUp]) { [weak self] event in
            self?.handle(event)
        }
        // An app opened while the drawer is closed is not on the allow list yet.
        appsObservation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            DispatchQueue.main.async { self?.allowNewApps() }
        }
        registerHotKey()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.settle() }
    }

    func stop() {
        appsObservation = nil
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let hotKeyHandler { RemoveEventHandler(hotKeyHandler) }
        hotKey = nil
        hotKeyHandler = nil
        restore(refresh: false)
        scanGeneration += 1
        loading = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        popover?.close()
        popover?.contentViewController = nil
        popover = nil
        if let separator { NSStatusBar.system.removeStatusItem(separator) }
        if let trigger { NSStatusBar.system.removeStatusItem(trigger) }
        separator = nil
        trigger = nil
        items = []
        message = nil
    }

    @objc func togglePopover() {
        guard let popover, let button = trigger?.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        trusted = AXIsProcessTrusted()
        if !trusted { restore(refresh: false) }
        if !collapsed { refresh() }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    @objc private func hideNow() { refresh { [weak self] in self?.hide() } }

    func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        refresh()
    }

    func refresh(then done: (() -> Void)? = nil) {
        guard trigger != nil, !collapsed else { return }
        trusted = AXIsProcessTrusted()
        scanGeneration += 1
        let token = scanGeneration
        guard trusted else { loading = false; items = []; return }
        loading = true
        let processes = DrawerProcess.running()
        worker.async { [weak self] in
            let results = DrawerScanner.scan(processes)
            DispatchQueue.main.async {
                guard let self, self.trigger != nil, self.scanGeneration == token else { return }
                self.dividerX = self.separator?.button?.window?.frame.minX
                self.items = results
                if UserDefaults.standard.object(forKey: self.storeKey) == nil, let dividerX = self.dividerX {
                    self.save(results.filter { ($0.x ?? .infinity) < dividerX }.map(\.bundle))
                }
                self.noteNewApps(results)
                self.loading = false
                done?()
            }
        }
    }

    func hide() {
        guard trigger != nil, !collapsed else { return }
        guard !drawer.isEmpty else {
            // Nothing to hide; the divider only shows up again while ⌘ is held.
            if #available(macOS 27, *) { separator?.button?.title = ""; separator?.length = 0 }
            return
        }
        trusted = AXIsProcessTrusted()
        guard trusted else { message = "Activa Accesibilidad primero."; return }
        message = nil
        guard let separator, let divider = separator.button?.window,
              let triggerFrame = trigger?.button?.window?.frame,
              divider.frame.maxX <= triggerFrame.minX + 3 else {
            message = "Mantén ⌘ y coloca el separador | a la izquierda del cajón."
            return
        }
        guard !needsInstall else { return }
        // Reaching just past the notch is enough; a divider wider than the free space is
        // dropped by macOS and then hides nothing.
        let screen = divider.screen ?? NSScreen.main
        let edge = screen?.auxiliaryTopRightArea?.minX ?? screen?.frame.midX ?? 0
        operationGeneration += 1
        let token = operationGeneration
        popover?.performClose(nil)
        if #available(macOS 27, *) {
            separator.button?.title = ""
            separator.length = 0
            applyHiding(token: token)
        } else {
            separator.button?.title = ""
            separator.length = max(divider.frame.maxX - edge - 24, 40)
        }
        collapsed = true
        peeking = false
        rehideOnClick = false
        updateIcon()
        startSafety()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, self.operationGeneration == token, self.collapsed else { return }
            guard let frame = self.trigger?.button?.window?.frame,
                  NSScreen.screens.contains(where: { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }) else {
                self.restore()
                self.message = "Se restauró la barra porque el cajón quedó fuera de pantalla."
                return
            }
        }
    }

    private func applyHiding(token: Int) {
        knownBundles.formUnion(runningBundles())
        visibility.hide(Set(drawer.map(\.bundle)), keeping: knownBundles) { [weak self] success in
            guard let self, !success, self.operationGeneration == token else { return }
            self.restore(refresh: false)
            self.message = "macOS no permitió ocultar los iconos."
        }
    }

    /// Takes the app out of the drawer without closing the panel.
    func remove(_ item: DrawerItem) {
        guard editableInPanel else { return }
        var bundles = stored
        bundles.remove(item.bundle)
        save(bundles)
        guard collapsed else { return }
        if drawer.isEmpty {
            restore(refresh: false)
            hide()
        } else {
            operationGeneration += 1
            applyHiding(token: operationGeneration)
        }
    }

    func dismissGuide() {
        showsGuide = false
        UserDefaults.standard.set(true, forKey: "modules.menuDrawer.guideSeen")
    }

    func restore(refresh shouldRefresh: Bool = true) {
        operationGeneration += 1
        visibility.restore()
        separator?.length = 12
        separator?.button?.title = "|"
        collapsed = false
        timer?.invalidate()
        timer = nil
        updateIcon()
        if shouldRefresh { refresh() }
    }

    /// Shows the drawer icons in the bar until the next click elsewhere.
    func showInBar() {
        popover?.performClose(nil)
        restore()
        rehideOnClick = true
    }

    func open(_ item: DrawerItem) {
        guard trusted else { return }
        popover?.performClose(nil)
        let wasHidden = collapsed
        if wasHidden { restore(refresh: false) }
        rehideOnClick = true
        let token = operationGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasHidden ? 0.45 : 0.12)) { [weak self] in
            guard let self, self.trigger != nil, self.operationGeneration == token else { return }
            self.worker.async { [weak self] in
                let success = DrawerScanner.press(item)
                DispatchQueue.main.async {
                    guard let self, self.trigger != nil, self.operationGeneration == token else { return }
                    self.message = success ? nil : "No se pudo abrir \(item.appName). Prueba su icono original."
                }
            }
        }
    }

    /// Replaces any copy in /Applications (to the Trash) and relaunches from there.
    func installInApplications() {
        guard !installing else { return }
        installing = true
        let target = URL(fileURLWithPath: "/Applications/Linde.app")
        let files = FileManager.default
        do {
            if files.fileExists(atPath: target.path) { try files.trashItem(at: target, resultingItemURL: nil) }
            try files.copyItem(at: Bundle.main.bundleURL, to: target)
        } catch {
            message = "No se pudo copiar Linde a Aplicaciones."
            installing = false
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: target, configuration: configuration) { [weak self] _, error in
            DispatchQueue.main.async {
                if error == nil { NSApp.terminate(nil) }
                else {
                    self?.installing = false
                    self?.message = "Linde está en Aplicaciones; ábrela desde allí."
                }
            }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if !rehideOnClick { scheduleSettle(after: 0.3) }
    }

    // ⌘ over the menu bar reveals the drawer so its icons can be dragged; releasing hides it again.
    private func handle(_ event: NSEvent) {
        guard trigger != nil, trusted else { return }
        let inBar = menuBarContains(NSEvent.mouseLocation)
        switch event.type {
        case .flagsChanged:
            let command = event.modifierFlags.contains(.command)
            if command && inBar && (collapsed || separator?.length == 0) {
                restore(refresh: false)
                peeking = true
            } else if !command && peeking {
                scheduleSettle(after: 0.6)
            }
        case .leftMouseDown:
            if inBar && event.modifierFlags.contains(.command) {
                draggingInBar = true
                draggedBundle = bundle(at: NSEvent.mouseLocation)
            } else if !inBar && rehideOnClick {
                scheduleSettle(after: 0.5)
            }
        case .leftMouseUp where draggingInBar:
            draggingInBar = false
            peeking = true
            scheduleSettle(after: 0.6)
        default:
            break
        }
    }

    private func scheduleSettle(after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.settle() }
    }

    private func settle() {
        guard trigger != nil, !collapsed, NSEvent.pressedMouseButtons == 0,
              !NSEvent.modifierFlags.contains(.command) else { return }
        peeking = false
        rehideOnClick = false
        refresh { [weak self] in
            self?.applyDrop()
            self?.hide()
        }
    }

    /// The app under the pointer when a ⌘ + drag starts in the menu bar.
    private func bundle(at point: CGPoint) -> String? {
        guard let top = NSScreen.screens.first?.frame.maxY else { return nil }
        var element: AXUIElement?
        var pid: pid_t = 0
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(top - point.y), &element) == .success,
              let element, AXUIElementGetPid(element, &pid) == .success,
              let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
              bundle != Bundle.main.bundleIdentifier, !bundle.hasPrefix("com.apple.") else { return nil }
        return bundle
    }

    private func applyDrop() {
        guard let bundle = draggedBundle, let dividerX else { return }
        draggedBundle = nil
        let positions = items.filter { $0.bundle == bundle }.compactMap(\.x)
        guard !positions.isEmpty else { return }
        var bundles = stored
        if positions.contains(where: { $0 < dividerX }) { bundles.insert(bundle) } else { bundles.remove(bundle) }
        save(bundles)
    }

    private func save<S: Sequence>(_ bundles: S) where S.Element == String {
        stored = Set(bundles)
        UserDefaults.standard.set(stored.sorted(), forKey: storeKey)
    }

    private func runningBundles() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    private func allowNewApps() {
        guard #available(macOS 27, *), collapsed, !runningBundles().isSubset(of: knownBundles) else { return }
        restore(refresh: false)
        // Gives a just-opened app time to add its icon, so that it can be noticed.
        scheduleSettle(after: 2.5)
    }

    private func noteNewApps(_ results: [DrawerItem]) {
        let bundles = Set(results.map(\.bundle))
        let firstRun = UserDefaults.standard.object(forKey: seenKey) == nil
        if autoAdd, !firstRun, editableInPanel {
            let newcomers = bundles.subtracting(seen).filter { !$0.hasPrefix("com.apple.") }
            if !newcomers.isEmpty { save(stored.union(newcomers)) }
        }
        guard firstRun || !bundles.isSubset(of: seen) else { return }
        seen.formUnion(bundles)
        UserDefaults.standard.set(seen.sorted(), forKey: seenKey)
    }

    /// ⌃⌥C opens the drawer from anywhere. A Carbon hot key needs no extra permission.
    private func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let module = Unmanaged<MenuDrawerModule>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { module.togglePopover() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &hotKeyHandler)
        RegisterEventHotKey(UInt32(kVK_ANSI_C), UInt32(controlKey | optionKey),
                            EventHotKeyID(signature: OSType(0x4C6E6443), id: 1),
                            GetApplicationEventTarget(), 0, &hotKey)
    }

    private func menuBarContains(_ point: CGPoint) -> Bool {
        NSScreen.screens.contains { screen in
            let height = max(NSStatusBar.system.thickness, screen.safeAreaInsets.top)
            return NSRect(x: screen.frame.minX, y: screen.frame.maxY - height,
                          width: screen.frame.width, height: height).contains(point)
        }
    }

    private func startSafety() {
        let check = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self, self.collapsed, !AXIsProcessTrusted() else { return }
            self.restore(refresh: false)
            self.message = "La barra se restauró al cambiar los permisos."
        }
        check.tolerance = 0.3
        RunLoop.main.add(check, forMode: .common)
        timer = check
    }

    private func updateIcon() {
        trigger?.button?.image = NSImage(systemSymbolName: collapsed ? "square.grid.2x2.fill" : "square.grid.2x2",
                                         accessibilityDescription: "Cajón de iconos")
    }
}
