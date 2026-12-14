import Foundation

/// Lifecycle calls are performed on the main thread.
protocol LindeModule: AnyObject {
    var id: String { get }
    func start()
    func stop()
}

final class LindeModuleRegistry {
    private var modules: [String: LindeModule] = [:]
    private var active: Set<String> = []

    func register(_ module: LindeModule) {
        precondition(modules[module.id] == nil)
        modules[module.id] = module
    }

    func setEnabled(_ enabled: Bool, id: String) {
        guard let module = modules[id] else { return }
        if enabled {
            if active.insert(id).inserted { module.start() }
        } else if active.remove(id) != nil {
            module.stop()
        }
    }

    func stopAll() {
        for id in Array(active) { setEnabled(false, id: id) }
    }
}
