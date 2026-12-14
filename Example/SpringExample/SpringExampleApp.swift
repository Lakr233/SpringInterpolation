import SwiftUI

@main
struct SpringExampleApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView().background(.thinMaterial)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
    }
}
