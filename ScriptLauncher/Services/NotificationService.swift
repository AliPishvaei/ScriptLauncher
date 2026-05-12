import Foundation
import UserNotifications

final class NotificationService {
    static let shared = NotificationService()
    private init() {}

    private let center = UNUserNotificationCenter.current()

    func requestAuthorizationIfNeeded() {
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                self.center.requestAuthorization(options: [.alert, .sound]) { _, error in
                    if let error = error {
                        NSLog("NotificationService: auth error: \(error)")
                    }
                }
            default:
                break
            }
        }
    }

    func notifySuccess(name: String) {
        let content = UNMutableNotificationContent()
        content.title = name
        content.body = "Finished successfully."
        content.sound = nil
        post(content)
    }

    func notifyFailure(name: String, exitCode: Int32, stderr: String) {
        let content = UNMutableNotificationContent()
        content.title = "\(name) failed"
        let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            content.body = "Exit code \(exitCode)."
        } else {
            let snippet = String(trimmed.prefix(240))
            content.body = "Exit code \(exitCode). \(snippet)"
        }
        content.sound = .default
        post(content)
    }

    private func post(_ content: UNMutableNotificationContent) {
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        center.add(request) { error in
            if let error = error {
                NSLog("NotificationService: post error: \(error)")
            }
        }
    }
}
