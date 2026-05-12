import Foundation
import ServiceManagement

@MainActor
final class LaunchAtLoginService: ObservableObject {
    static let shared = LaunchAtLoginService()

    @Published var isEnabled: Bool = false {
        didSet { apply(isEnabled) }
    }

    private init() {
        self.isEnabled = SMAppService.mainApp.status == .enabled
    }

    func refresh() {
        let current = SMAppService.mainApp.status == .enabled
        if current != isEnabled {
            isEnabled = current
        }
    }

    private func apply(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            NSLog("LaunchAtLoginService: failed to set state to \(enabled): \(error)")
        }
    }
}
