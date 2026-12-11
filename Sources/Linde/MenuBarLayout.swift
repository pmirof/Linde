import ApplicationServices

enum NotchAnchor: Equatable {
    case screenTop
    case cameraOnly(height: CGFloat)
    case belowMenuBar
}

struct MenuBarLayout: Equatable {
    let processID: pid_t
    let band: CGRect
    let primaryScreenTop: CGFloat

    static func anchor(for panel: CGRect, cameraWidth: CGFloat, relativeTo band: CGRect,
                       occupied: [CGRect]?) -> NotchAnchor {
        guard panel.intersects(band) else { return .screenTop }
        let paddedPanel = panel.insetBy(dx: -6, dy: 0)
        guard let occupied else { return cameraWidth > 0 ? .screenTop : .belowMenuBar }
        if !occupied.contains(where: { $0.intersects(paddedPanel) }) { return .screenTop }
        return cameraWidth > 0 ? .cameraOnly(height: band.height) : .belowMenuBar
    }

    func occupiedFrames(statusProcesses: [pid_t]) -> [CGRect]? {
        guard AXIsProcessTrusted(),
              let menus = menuFrames(for: processID, attribute: kAXMenuBarAttribute) else { return nil }
        let statusItems: [CGRect]
        if #available(macOS 27, *) {
            statusItems = accessibilityStatusFrames(statusProcesses)
        } else {
            statusItems = statusItemFrames() ?? accessibilityStatusFrames(statusProcesses)
        }
        return menus + statusItems
    }

    private func accessibilityStatusFrames(_ processes: [pid_t]) -> [CGRect] {
        processes.flatMap { menuFrames(for: $0, attribute: kAXExtrasMenuBarAttribute) ?? [] }
    }

    private func menuFrames(for pid: pid_t, attribute menuAttribute: String) -> [CGRect]? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)
        guard let value = attribute(menuAttribute, on: app),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let menuBar = value as! AXUIElement
        AXUIElementSetMessagingTimeout(menuBar, 0.08)
        guard let children = attribute(kAXChildrenAttribute, on: menuBar) as? [AXUIElement] else { return nil }
        var frames: [CGRect] = []
        for item in children {
            AXUIElementSetMessagingTimeout(item, 0.08)
            guard let point = attribute(kAXPositionAttribute, on: item),
                  let size = attribute(kAXSizeAttribute, on: item),
                  CFGetTypeID(point) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { continue }
            var origin = CGPoint.zero
            var dimensions = CGSize.zero
            guard AXValueGetValue(point as! AXValue, .cgPoint, &origin),
                  AXValueGetValue(size as! AXValue, .cgSize, &dimensions) else { continue }
            let frame = screenFrame(CGRect(origin: origin, size: dimensions))
            if frame.intersects(band) { frames.append(frame) }
        }
        return frames.isEmpty ? nil : frames
    }

    private func statusItemFrames() -> [CGRect]? {
        let flags: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(flags, kCGNullWindowID) as? [[String: Any]] else { return nil }
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))
        let items = windows.compactMap { window -> CGRect? in
            guard window[kCGWindowLayer as String] as? Int == statusLevel,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.height <= band.height + 2 else { return nil }
            let frame = screenFrame(rect)
            return frame.intersects(band) ? frame : nil
        }
        return items.isEmpty ? nil : items
    }

    private func attribute(_ name: String, on element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private func screenFrame(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenTop - rect.maxY, width: rect.width, height: rect.height)
    }
}
