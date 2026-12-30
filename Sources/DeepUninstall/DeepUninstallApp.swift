import AppKit
import SwiftUI

@main
struct DeepUninstallApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel.shared
    private var management: AppManagement { model.management }

    var body: some Scene {
        Window("DeepUninstall", id: "main") {
            Group {
                if management.mustUpdate {
                    RequiredUpdateView(management: management)
                } else {
                    ContentView(model: model)
                }
            }
            .frame(minWidth: 860, minHeight: 540)
            .task { await management.checkAtLaunch() }
        }
        .defaultSize(width: 1040, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Application…") { model.showOpenPanel() }
                    .keyboardShortcut("o")
            }
            CommandGroup(after: .appInfo) {
                if management.isConnected {
                    Button("Check for Updates…") { Task { await management.checkNow() } }
                }
            }
            CommandGroup(replacing: .help) {
                if management.canGiveFeedback { Button("Send Feedback…") { management.feedback = .problem } }
                if management.canRate { Button("Rate DeepUninstall…") { management.feedback = .rating } }
                Button("What's New") { management.showAllNews() }
                Divider()
                Link("DeepUninstall on GitHub", destination: AppManagement.website)
            }
            CommandGroup(after: .newItem) {
                Button("Reload Applications") { Task { await model.loadApps() } }
                    .keyboardShortcut("r")
            }
        }
        Settings { SettingsView(exclusions: model.exclusions, management: management) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Apps dropped on the Dock icon.
    func application(_ application: NSApplication, open urls: [URL]) {
        AppModel.shared.open(urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
