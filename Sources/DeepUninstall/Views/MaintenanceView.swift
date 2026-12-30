import AppKit
import DeepUninstallCore
import SwiftUI

extension MaintenanceTask {
    var title: LocalizedStringKey {
        switch self {
        case .flushDNS: "Clear DNS Cache"
        case .rebuildOpenWith: "Repair “Open With” Menu"
        case .resetQuickLook: "Reset Quick Look"
        case .reindexSpotlight: "Rebuild Spotlight Index"
        case .deleteSnapshots: "Delete Local Time Machine Snapshots"
        }
    }

    var explanation: LocalizedStringKey {
        switch self {
        case .flushDNS: "When a website doesn't open although it works on other devices."
        case .rebuildOpenWith: "When the menu shows apps that are gone or twice."
        case .resetQuickLook: "When previews are wrong or don't show up."
        case .reindexSpotlight: "When search misses files. Your Mac may be slower until the index is complete."
        case .deleteSnapshots: "Frees space at once. You can't go back to these snapshots; backups on other disks stay."
        }
    }

    var symbol: String {
        switch self {
        case .flushDNS: "network"
        case .rebuildOpenWith: "contextualmenu.and.cursorarrow"
        case .resetQuickLook: "eye"
        case .reindexSpotlight: "magnifyingglass"
        case .deleteSnapshots: "clock.arrow.circlepath"
        }
    }
}

struct MaintenanceView: View {
    let management: AppManagement
    @State private var running: MaintenanceTask?
    @State private var outcome: [MaintenanceTask: String] = [:]
    @State private var confirmSnapshots = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Maintenance").font(.title2.weight(.semibold))
                Text("Each of these fixes one specific problem. They don't make a healthy Mac faster.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            Divider()
            List {
                ForEach(MaintenanceTask.allCases.filter { management.isOn(Feature.maintenance($0)) }) { task in row(task) }
                HStack(spacing: 12) {
                    Image(systemName: "power").foregroundStyle(.tint).frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Login Items & Background Apps").font(.body.weight(.medium))
                        Text("Choose what starts with your Mac in System Settings.").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open…") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
                    }
                }
                .padding(.vertical, 6)
            }
            .listStyle(.inset)
        }
        .confirmationDialog("Delete all local snapshots?", isPresented: $confirmSnapshots) {
            Button("Delete", role: .destructive) { run(.deleteSnapshots) }
        } message: {
            Text("This can't be undone.")
        }
    }

    private func row(_ task: MaintenanceTask) -> some View {
        HStack(spacing: 12) {
            Image(systemName: task.symbol).foregroundStyle(.tint).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title).font(.body.weight(.medium))
                Text(task.explanation).font(.caption).foregroundStyle(.secondary)
                if let message = outcome[task] { Text(message).font(.caption.weight(.medium)) }
            }
            Spacer()
            if task.requiresAdmin {
                Image(systemName: "lock.fill").foregroundStyle(.secondary).help(Text("Requires administrator password"))
            }
            if running == task {
                ProgressView().controlSize(.small)
            } else {
                Button("Run") { if task == .deleteSnapshots { confirmSnapshots = true } else { run(task) } }
                    .disabled(running != nil)
            }
        }
        .padding(.vertical, 6)
    }

    private func run(_ task: MaintenanceTask) {
        Task {
            running = task
            outcome[task] = nil
            outcome[task] = await task.run()?.localized ?? String(localized: "Done")
            running = nil
        }
    }
}

struct SettingsView: View {
    let exclusions: Exclusions
    @Bindable var management: AppManagement
    @State private var code = ""
    @State private var codeMessage: LocalizedStringKey?

    var body: some View {
        Form {
            if management.isConnected {
                Section("Updates") {
                    Toggle("Check for updates when the app opens", isOn: $management.checksAutomatically)
                    if management.hasCode {
                        LabeledContent("Personal code") {
                            Button("Remove") { Task { await management.removeCode() } }
                        }
                    } else {
                        LabeledContent("Personal code") {
                            TextField("", text: $code, prompt: Text("Only if you were given one")).labelsHidden().onSubmit(enterCode)
                            Button("Use", action: enterCode).disabled(code.isEmpty)
                        }
                    }
                    if let codeMessage { Text(codeMessage).font(.callout).foregroundStyle(.secondary) }
                }
            }
            Section("Always keep") {
                if exclusions.paths.isEmpty {
                    Text("Right-click an item in a list and choose “Always Keep” to never see it again.")
                        .foregroundStyle(.secondary)
                }
                ForEach(exclusions.paths, id: \.self) { path in
                    HStack {
                        Text(verbatim: (path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Remove") { exclusions.remove(path) }
                    }
                }
            }
            Section("Removal log") {
                HStack {
                    Text("Everything that was removed is written to a text file on this Mac.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Show Log") { NSWorkspace.shared.open(RemovalLog.defaultURL) }
                        .disabled(!FileManager.default.fileExists(atPath: RemovalLog.defaultURL.path))
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: management.isConnected ? 460 : 340)
    }

    private func enterCode() {
        Task {
            switch await management.enter(code: code) {
            case .accepted: (code, codeMessage) = ("", "The code works.")
            case .unknown: codeMessage = "This code is not known."
            case .tryLater: codeMessage = "Couldn't check the code. Try again later."
            }
        }
    }
}
