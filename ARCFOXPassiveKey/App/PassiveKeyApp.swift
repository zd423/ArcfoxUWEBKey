import SwiftUI

@main
struct PassiveKeyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var engine = PassiveKeyEngine.shared
    @StateObject private var config = ConfigStore.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(engine)
                .environmentObject(config)
                .task {
                    await engine.requestPermissions()
                    engine.start()
                }
        }
    }
}
