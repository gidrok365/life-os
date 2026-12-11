import SwiftUI

@main
struct LifeOSApp: App {
    @StateObject private var sleep = SleepModel.live()

    var body: some Scene {
        WindowGroup {
            SleepScreen()
                .environmentObject(sleep)
                .task { await sleep.start() }
        }
    }
}
