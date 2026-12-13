import SwiftData
import SwiftUI
import UserNotifications

@main
struct LexeoApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            HomeView()
                .background(KeyboardDismissal())
                .tint(Color("AccentColor"))
                .task { await NotificationService.requestAuthorization() }
        }
        .modelContainer(Store.container)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { NotificationService.reschedule() }
        }
    }
}

@MainActor
@Observable
final class Router {
    static let shared = Router()
    var reviewWordID: UUID?
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        NotificationService.registerCategories()
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await NotificationService.handle(response)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
