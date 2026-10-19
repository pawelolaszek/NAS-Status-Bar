import SwiftUI

@main
struct MyApp: App {
    @StateObject private var nasManager = NASManager()
    
    var body: some Scene {
        MenuBarExtra {
            ContentView(manager: nasManager)
        } label: {
            Image(nsImage: nasManager.menuBarImage)
        }
        .menuBarExtraStyle(.window)
    }
}
