import Cocoa
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let center = UNUserNotificationCenter.current()

    func applicationDidFinishLaunching(_ notification: Notification) {
        center.delegate = self
        let notificationCenter = center
        let args = Array(CommandLine.arguments.dropFirst())

        // No (or unknown) arguments: we were launched by clicking a delivered
        // notification. The response arrives through didReceive below; if it
        // never does (e.g. launched by hand), give up after a while.
        guard let verb = args.first else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { exit(0) }
            return
        }

        switch verb {
        case "status":
            notificationCenter.getNotificationSettings { settings in
                print("authorizationStatus=\(settings.authorizationStatus.rawValue) alertSetting=\(settings.alertSetting.rawValue)")
                exit(0)
            }

        case "remove":
            guard args.count >= 2 else { exit(1) }
            notificationCenter.removeDeliveredNotifications(withIdentifiers: [args[1]])
            notificationCenter.removePendingNotificationRequests(withIdentifiers: [args[1]])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { exit(0) }

        case "post":
            // post <url-or-empty> <title> <subtitle> <message> <identifier> [thread-id]
            let url = args.count > 1 ? args[1] : ""
            let title = args.count > 2 ? args[2] : "Calendar"
            let subtitle = args.count > 3 ? args[3] : ""
            let message = args.count > 4 ? args[4] : ""
            let identifier = args.count > 5 ? args[5] : UUID().uuidString
            let thread = args.count > 6 ? args[6] : nil

            let post = {
                let content = UNMutableNotificationContent()
                content.title = title
                content.subtitle = subtitle
                content.body = message
                if let thread, !thread.isEmpty { content.threadIdentifier = thread }
                if !url.isEmpty { content.userInfo = ["url": url] }
                let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
                notificationCenter.add(request) { error in
                    exit(error == nil ? 0 : 5)
                }
            }

            notificationCenter.getNotificationSettings { settings in
                switch settings.authorizationStatus {
                case .authorized, .provisional, .ephemeral:
                    post()
                case .notDetermined:
                    // Do not hang the workflow forever on an unanswered prompt.
                    DispatchQueue.global().asyncAfter(deadline: .now() + 20) { exit(4) }
                    notificationCenter.requestAuthorization(options: [.alert]) { granted, _ in
                        guard granted else { exit(3) }
                        post()
                    }
                default:
                    exit(3)
                }
            }

        default:
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { exit(0) }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let urlString = response.notification.request.content.userInfo["url"] as? String,
           !urlString.isEmpty,
           let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
        completionHandler()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { exit(0) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner])
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
