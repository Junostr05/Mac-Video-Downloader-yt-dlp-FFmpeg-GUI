import AppKit
import Observation
import UserNotifications

@MainActor
final class Notifier {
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

@MainActor
final class ActivityIndicator {
    private var activity: NSObjectProtocol?

    private var task: Task<Void, Never>?

    func observe(_ activeCount: @escaping @MainActor () -> Int) {
        if #available(macOS 26, *) {
            task = Task { [weak self] in
                for await count in Observations({ activeCount() }) {
                    self?.update(count)
                }
            }
        } else {
            track(activeCount)
        }
    }

    private func track(_ activeCount: @escaping @MainActor () -> Int) {
        let count = withObservationTracking {
            activeCount()
        } onChange: { [weak self] in
            Task { @MainActor in self?.track(activeCount) }
        }
        update(count)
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
