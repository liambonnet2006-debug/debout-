import SwiftUI
import UserNotifications

@main
struct DeboutApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase
    private let notificationDelegate = NotificationDelegate()

    init() {
        UNUserNotificationCenter.current().delegate = notificationDelegate
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.sunrise)
                .onReceive(NotificationCenter.default.publisher(for: .deboutPendingLaunch)) { _ in
                    model.checkForWake()
                }
                // Schéma maison debout://invite/CODE (bouton de la page web, QR…).
                .onOpenURL { url in model.handle(url: url) }
                // Universal Links https://<domaine>/invite/CODE.
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { model.handle(url: url) }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await model.becameActive() }
        }
    }
}
