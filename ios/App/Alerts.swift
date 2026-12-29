import BackgroundTasks
import UserNotifications

/// Phone-side alerts. iOS decides how often the app may check, so they can arrive late.
final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Alerts()
    static let task = "uk.co.jzmxl.slabsquare.refresh"
    @MainActor var open: ((URL) -> Void)? {
        didSet { if let waiting, let open { self.waiting = nil; open(waiting) } }
    }
    @MainActor private var waiting: URL?

    static func allow() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: task)
        request.earliestBeginDate = Date().addingTimeInterval(20 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    static func cancel() { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: task) }

    static func send(_ stories: [Story]) async {
        for story in stories.prefix(3) {
            let note = UNMutableNotificationContent()
            note.title = story.title
            note.body = story.summary.isEmpty ? story.source : story.summary
            note.sound = .default
            note.userInfo = ["link": story.link]
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: story.link, content: note, trigger: nil))
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let text = response.notification.request.content.userInfo["link"] as? String, let link = SafeLink.web(text) else { return }
        await MainActor.run { if let open { open(link) } else { waiting = link } }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner] }
}
