import AppKit
import ApplicationServices

struct DrawerItem: Identifiable {
    let pid: pid_t
    let bundle: String
    let appName: String
    let name: String
    let identifier: String?
    let index: Int
    let x: CGFloat?
    var id: String { "\(pid):\(index):\(identifier ?? "")" }
}

struct DrawerProcess {
    let pid: pid_t
    let bundle: String
    let name: String

    static func running() -> [DrawerProcess] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard let bundle = app.bundleIdentifier,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  !app.isTerminated else { return nil }
            return DrawerProcess(pid: app.processIdentifier, bundle: bundle,
                                 name: app.localizedName ?? bundle)
        }
    }
}

enum DrawerScanner {
    private static func elements(_ pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.06)
        guard let raw = attribute(kAXExtrasMenuBarAttribute, on: app),
              CFGetTypeID(raw) == AXUIElementGetTypeID() else { return [] }
        let menu = raw as! AXUIElement
        AXUIElementSetMessagingTimeout(menu, 0.06)
        return attribute(kAXChildrenAttribute, on: menu) as? [AXUIElement] ?? []
    }

    private static func text(_ element: AXUIElement, _ key: String) -> String? {
        attribute(key, on: element) as? String
    }

    private static func name(_ element: AXUIElement, fallback: String) -> String {
        [text(element, kAXTitleAttribute), text(element, kAXDescriptionAttribute)]
            .compactMap { $0 }.first { !$0.isEmpty } ?? fallback
    }

    private static func position(_ element: AXUIElement) -> CGPoint? {
        guard let raw = attribute(kAXPositionAttribute, on: element),
              CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(raw as! AXValue, .cgPoint, &point) ? point : nil
    }

    private static func canPress(_ element: AXUIElement) -> Bool {
        var actions: CFArray?
        guard AXUIElementCopyActionNames(element, &actions) == .success else { return false }
        return (actions as? [String])?.contains(kAXPressAction) == true
    }

    static func scan(_ processes: [DrawerProcess]) -> [DrawerItem] {
        guard AXIsProcessTrusted() else { return [] }
        return processes.flatMap { process -> [DrawerItem] in
            elements(process.pid).enumerated().compactMap { index, element -> DrawerItem? in
                AXUIElementSetMessagingTimeout(element, 0.06)
                guard canPress(element) else { return nil }
                let title = name(element, fallback: process.name)
                let identifier = text(element, kAXIdentifierAttribute)
                let x = position(element)?.x
                return DrawerItem(pid: process.pid, bundle: process.bundle, appName: process.name, name: title,
                                  identifier: identifier, index: index, x: x)
            }
        }.sorted { a, b in
            a.appName == b.appName ? a.index < b.index : a.appName.localizedStandardCompare(b.appName) == .orderedAscending
        }
    }

    static func press(_ item: DrawerItem) -> Bool {
        guard AXIsProcessTrusted(),
              NSRunningApplication(processIdentifier: item.pid)?.bundleIdentifier == item.bundle else { return false }
        let candidates = elements(item.pid)
        let element: AXUIElement?
        if let identifier = item.identifier, !identifier.isEmpty {
            element = candidates.first { text($0, kAXIdentifierAttribute) == identifier }
        } else if candidates.indices.contains(item.index) {
            let candidate = candidates[item.index]
            element = name(candidate, fallback: item.appName) == item.name ? candidate : nil
        } else { element = nil }
        guard let element else { return false }
        AXUIElementSetMessagingTimeout(element, 0.15)
        guard canPress(element) else { return false }
        return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }
}
