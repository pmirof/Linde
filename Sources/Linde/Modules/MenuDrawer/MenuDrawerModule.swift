import AppKit
import ApplicationServices
import SwiftUI

final class MenuDrawerModule: NSObject, LindeModule, ObservableObject {
    let id = "menuDrawer"
    @Published private(set) var items: [DrawerItem] = []
    @Published private(set) var selected = Set(UserDefaults.standard.stringArray(forKey: "modules.menuDrawer.selectedBundles") ?? [])
    @Published private(set) var trusted = false
    @Published private(set) var loading = false
    @Published private(set) var collapsed = false
    @Published private(set) var pending = false
    @Published private(set) var message: String?
    @Published private(set) var experimentalAvailable = false

    private var trigger: NSStatusItem?
    private var separator: NSStatusItem?
    private var popover: NSPopover?
    private var timer: Timer?
    private var outsideMonitor: Any?
    private var scanGeneration = 0
    private var operationGeneration = 0
    private var baseline = Set<String>()
    private let worker = DispatchQueue(label: "local.linde.drawer", qos: .userInitiated)
    private let visibility = DrawerVisibility27()

    var modern: Bool {
        if #available(macOS 27, *) { return true }
        return false
    }
    var hideable: Set<String> {
        Set(items.map(\.bundle)).intersection(selected).filter { !$0.hasPrefix("com.apple.") }
    }

    func start() {
        guard trigger == nil else { return }
        // A genuine status item, independent of Linde's notch and existing status menu.
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "Linde.MenuDrawer.Trigger"
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        item.button?.toolTip = "Cajón de iconos de Linde"
        trigger = item
        updateIcon()
        if !modern {
            let divider = NSStatusBar.system.statusItem(withLength: 12)
            divider.autosaveName = "Linde.MenuDrawer.Separator"
            divider.button?.title = "|"
            divider.button?.toolTip = "⌘ + arrastrar para colocar los iconos a la izquierda"
            divider.button?.target = self
            divider.button?.action = #selector(showAll)
            separator = divider
        }
        let panel = NSPopover()
        panel.behavior = .transient
        panel.contentSize = NSSize(width: 350, height: 390)
        panel.contentViewController = NSHostingController(rootView: MenuDrawerView(module: self))
        popover = panel
        trusted = AXIsProcessTrusted()
    }

    func stop() {
        restore(refresh: false)
        scanGeneration += 1
        loading = false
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

    @objc private func togglePopover() {
        guard let popover, let button = trigger?.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        trusted = AXIsProcessTrusted()
        if !trusted { restore(refresh: false) }
        if modern { experimentalAvailable = visibility.available }
        if !collapsed && !pending { refresh() }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    @objc private func showAll() { restore() }

    func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        refresh()
    }

    func refresh() {
        guard trigger != nil, !collapsed, !pending else { return }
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
                self.items = results
                self.loading = false
            }
        }
    }

    func toggleSelection(_ item: DrawerItem) {
        guard !collapsed, !pending, !item.bundle.hasPrefix("com.apple.") else { return }
        if selected.contains(item.bundle) { selected.remove(item.bundle) }
        else { selected.insert(item.bundle) }
        UserDefaults.standard.set(selected.sorted(), forKey: "modules.menuDrawer.selectedBundles")
    }

    func hide() {
        guard trigger != nil, !loading, !collapsed, !pending else { return }
        trusted = AXIsProcessTrusted()
        guard trusted else { message = "Activa Accesibilidad primero."; return }
        message = nil
        operationGeneration += 1
        let token = operationGeneration
        if modern {
            guard !hideable.isEmpty, visibility.available else { message = "No hay selección compatible."; return }
            baseline = runningBundles()
            pending = true
            visibility.hide(hideable) { [weak self] success in
                guard let self, self.operationGeneration == token, self.trigger != nil else { return }
                self.pending = false
                self.collapsed = success
                self.updateIcon()
                if success { self.popover?.performClose(nil); self.startSafety() }
                else { self.message = "macOS rechazó la ocultación. La barra sigue visible." }
            }
        } else {
            guard let separator, let dividerFrame = separator.button?.window?.frame,
                  let triggerFrame = trigger?.button?.window?.frame,
                  dividerFrame.maxX <= triggerFrame.minX + 3 else {
                message = "Mantén ⌘ y coloca el separador | a la izquierda del cajón."
                return
            }
            popover?.performClose(nil)
            separator.button?.title = ""
            separator.length = 10_000
            collapsed = true
            updateIcon()
            startSafety()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self, self.operationGeneration == token, self.collapsed else { return }
                guard let frame = self.trigger?.button?.window?.frame,
                      NSScreen.screens.contains(where: { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }) else {
                    self.restore()
                    self.message = "Se restauró la barra porque el control quedó fuera de pantalla."
                    return
                }
            }
        }
    }

    func restore(refresh shouldRefresh: Bool = true) {
        operationGeneration += 1
        visibility.restore()
        separator?.length = 12
        separator?.button?.title = "|"
        pending = false
        collapsed = false
        timer?.invalidate()
        timer = nil
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        outsideMonitor = nil
        updateIcon()
        if shouldRefresh { refresh() }
    }

    func open(_ item: DrawerItem) {
        guard trusted, !pending else { return }
        popover?.performClose(nil)
        let wasHidden = collapsed
        if wasHidden { restore(refresh: false) }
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

    private func runningBundles() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    private func startSafety() {
        let check = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self, self.collapsed else { return }
            if !AXIsProcessTrusted() || (self.modern && self.baseline != self.runningBundles()) {
                self.restore(refresh: false)
                self.message = "La barra se restauró al cambiar los permisos o las aplicaciones abiertas."
            }
        }
        check.tolerance = 0.3
        RunLoop.main.add(check, forMode: .common)
        timer = check
        if modern {
            outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                guard let self, self.collapsed else { return }
                let point = NSEvent.mouseLocation
                if NSScreen.screens.contains(where: { screen in
                    let height = max(NSStatusBar.system.thickness, screen.safeAreaInsets.top)
                    return NSRect(x: screen.frame.minX, y: screen.frame.maxY-height,
                                  width: screen.frame.width, height: height).contains(point)
                }) { self.restore(refresh: false) }
            }
        }
    }

    private func updateIcon() {
        trigger?.button?.image = NSImage(systemSymbolName: collapsed ? "square.grid.2x2.fill" : "square.grid.2x2",
                                         accessibilityDescription: "Cajón de iconos")
    }
}
