import BackgroundTasks
import SwiftUI
import UserNotifications
import WerkbankKern

@main struct WerkbankApp: App {
  @UIApplicationDelegateAdaptor(Delegate.self) private var delegate
  @State private var app = AppModel.shared
  @Environment(\.scenePhase) private var phase
  var body: some Scene {
    WindowGroup {
      RootView().environment(app).environment(app.settings).environment(app.nav).environment(app.network).environment(app.pending).preferredColorScheme(app.settings.theme.scheme)
        .onOpenURL { app.open($0) }
    }
    .commands { WerkbankCommands(app: app) }
    .onChange(of: phase, initial: true) { old, new in app.move(from: old, to: new) }
    .backgroundTask(.appRefresh(Background.task)) { await AppModel.shared.background.look() }
  }
}

/// Für Meldungen: Antippen öffnet die Sitzung, im Vordergrund kommt keine. Und für die Tastatur, auf die vom ersten Mal an jemand achten muss.
final class Delegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
  func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool { UNUserNotificationCenter.current().delegate = self; _ = ScreenKeyboard.shared; return true }
  nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
    guard let id = r.notification.request.content.userInfo["session"] as? String else { return }
    await AppModel.shared.nav.open(.session(id))
  }
  nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [] }
}
