import AppKit
import Observation
import UserNotifications

/// Posts notifications for work that finishes while the app is in the background.
@MainActor
final class Notifier {
    /// The notification centre requires a real app bundle (not `swift run`/tests).
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleURL.pathExtension == "app" ? .current() : nil
    }

    func requestPermission() {
        center?.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func post(title: String, body: String) {
        guard let center, !NSApp.isActive else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}

/// Keeps the Dock badge current and the Mac awake while work is running.
@MainActor
final class ActivityIndicator {
    private var activity: NSObjectProtocol?
    private var task: Task<Void, Never>?

    func observe(_ model: AppModel) {
        task = Task { [weak self] in
            for await count in Observations({ model.activeCount }) {
                self?.update(count)
            }
        }
    }

    private func update(_ count: Int) {
        NSApp.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
        if count > 0, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleSystemSleepDisabled], reason: "Downloading or converting media")
        } else if count == 0, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }
}
