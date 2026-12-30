import SwiftUI

@main
struct WatchMouseMacApp: App {
    @StateObject private var server = MouseServer()

    init() {
        // Quit straight away if a copy is already running
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            exit(0)
        }
    }

    var body: some Scene {
        MenuBarExtra("Cursor", systemImage: "computermouse") {
            MenuContent(server: server)
        }
    }
}

struct MenuContent: View {
    @ObservedObject var server: MouseServer

    var body: some View {
        Text(server.status)
        Button("Quit") {
            server.mouse.release()
            NSApplication.shared.terminate(nil)
        }
    }
}
