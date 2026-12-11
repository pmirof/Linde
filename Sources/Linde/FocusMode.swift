import ApplicationServices

enum FocusMode {
    private static let prefix = "com.apple.menuextra."

    /// macOS shows its Focus item in the menu bar only while a mode is on. Nil when the menu bar can't be read.
    static func isActive(menuBarHosts: [pid_t]) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        var items: Set<String> = []
        for host in menuBarHosts {
            let app = AXUIElementCreateApplication(host)
            AXUIElementSetMessagingTimeout(app, 0.08)
            guard let menuBar = attribute(kAXExtrasMenuBarAttribute, on: app),
                  CFGetTypeID(menuBar) == AXUIElementGetTypeID() else { continue }
            collectItems(in: menuBar as! AXUIElement, depth: 0, into: &items)
        }
        // The clock is always there, so its absence means the read failed.
        guard items.contains(prefix + "clock") else { return nil }
        return items.contains(prefix + "focusmode")
    }

    private static func collectItems(in element: AXUIElement, depth: Int, into items: inout Set<String>) {
        AXUIElementSetMessagingTimeout(element, 0.08)
        if let identifier = attribute(kAXIdentifierAttribute, on: element) as? String, identifier.hasPrefix(prefix) {
            items.insert(identifier)
            return
        }
        guard depth < 3, let children = attribute(kAXChildrenAttribute, on: element) as? [AXUIElement] else { return }
        for child in children { collectItems(in: child, depth: depth + 1, into: &items) }
    }
}
