import AppKit
import Darwin

/// Removes icons from the macOS 27 menu bar without sending them to its overflow menu («).
/// macOS only honours the allow list for apps installed in /Applications, Linde included.
/// The private assertion can change or disappear in a future OS release.
final class DrawerVisibility27 {
    private var framework: UnsafeMutableRawPointer?
    private var active: NSObject?
    private var pending: NSObject?
    private var generation = 0
    private static var hiddenUntil = Date.distantPast

    /// macOS also hides the Focus moon meanwhile, and shows it again shortly after restoring.
    static var hidingMenuBar: Bool { hiddenUntil > Date() }

    var available: Bool {
        if framework == nil {
            framework = dlopen("/System/Library/PrivateFrameworks/MenuBarClientCore.framework/MenuBarClientCore", RTLD_NOW)
        }
        guard framework != nil,
              let a = NSClassFromString("MBAssessmentModeAssertion"),
              let c = NSClassFromString("MBAssessmentModeConfiguration") else { return false }
        return a.instancesRespond(to: NSSelectorFromString("activateWithConfiguration:completionHandler:"))
            && a.instancesRespond(to: NSSelectorFromString("invalidate"))
            && c.instancesRespond(to: NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:"))
    }

    func hide(_ bundles: Set<String>, keeping known: Set<String>, completion: @escaping (Bool) -> Void) {
        restore()
        Self.hiddenUntil = .distantFuture
        guard !bundles.isEmpty, available,
              let assertion = NSClassFromString("MBAssessmentModeAssertion") as? NSObject.Type,
              let config = NSClassFromString("MBAssessmentModeConfiguration") as? NSObject.Type,
              let allocated = config.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue()
        else { completion(false); return }
        let allowed = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            .union(known).subtracting(bundles).union([Bundle.main.bundleIdentifier ?? "", "com.apple.MenuBarAgent",
                                         "com.apple.controlcenter", "com.apple.systemuiserver"])
            .filter { !$0.isEmpty }.sorted()
        let systems = (0...8).map { NSNumber(value: $0) }
        guard let configuration = allocated.perform(
            NSSelectorFromString("initWithAllowedSystemItems:allowedBundleIdentifiers:"),
            with: systems, with: allowed
        )?.takeRetainedValue() else { completion(false); return }
        let request = assertion.init()
        pending = request
        let token = generation
        unsafeBitCast(request, to: DrawerAssertionBridge.self).activateWithConfiguration(configuration) { [weak self] error in
            let success = error == nil
            DispatchQueue.main.async {
                guard let self, self.generation == token, let request = self.pending else { return }
                self.pending = nil
                if success { self.active = request }
                else { self.invalidate(request) }
                completion(success)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.generation == token, self.pending != nil else { return }
            self.restore()
            completion(false)
        }
    }

    func restore() {
        generation += 1
        if Self.hiddenUntil > Date() { Self.hiddenUntil = Date().addingTimeInterval(2) }
        if let pending { invalidate(pending) }
        if let active { invalidate(active) }
        pending = nil
        active = nil
    }

    private func invalidate(_ object: NSObject) {
        unsafeBitCast(object, to: DrawerAssertionBridge.self).invalidate()
    }

    deinit {
        if let pending { invalidate(pending) }
        if let active { invalidate(active) }
    }
}

@objc private protocol DrawerAssertionBridge {
    func activateWithConfiguration(_ configuration: AnyObject, completionHandler: @escaping (NSError?) -> Void)
    func invalidate()
}
