import SwiftUI

@main
struct SleepMonitorApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(SleepSessionStore.shared)
        }
    }
}
