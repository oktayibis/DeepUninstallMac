import SwiftUI

/// Bottom of the sidebar. "Later" hides it until the next version.
struct UpdateBanner: View {
    let management: AppManagement
    let version: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Version \(version) is available", systemImage: "arrow.down.circle")
                .font(.callout.weight(.semibold))
            HStack {
                Button("Download") { management.openUpdate() }
                Button("Later") { management.postpone() }.buttonStyle(.borderless)
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .padding(8)
    }
}

/// Shown instead of the app when this version may not be used any more.
struct RequiredUpdateView: View {
    let management: AppManagement

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "arrow.down.circle.fill").font(.system(size: 56)).foregroundStyle(.tint)
            Text("Please update DeepUninstall").font(.title2.weight(.semibold))
            Text("This version has a problem and can't be used any more. The new version fixes it.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Download") { management.openUpdate() }
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct WhatsNewView: View {
    let releases: [AppStatusClient.Release]
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("What's New").font(.title2.weight(.semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(releases, id: \.version) { release in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(verbatim: release.version).font(.headline)
                            ForEach(release.notes, id: \.self) { Text(verbatim: "• \($0)") }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 280)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Done", action: onDone).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 440)
    }
}
