import SwiftUI

@main
struct NDVICamMonitorApp: App {
    @StateObject private var monitor = Monitor()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(monitor)
                .preferredColorScheme(.dark)
        }
    }
}
