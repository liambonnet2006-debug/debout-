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
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            model.alarmService.refreshReliability()
            model.checkForWake()
            Task { await model.backend.refreshAll() }
        }
    }
}
