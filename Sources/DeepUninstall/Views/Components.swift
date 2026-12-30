import AppKit
import DeepUninstallCore
import SwiftUI

extension LeftoverCategory {
    var title: String {
        switch self {
        case .application: String(localized: "Application")
        case .applicationSupport: String(localized: "Application Support")
        case .caches: String(localized: "Caches")
        case .preferences: String(localized: "Preferences")
        case .containers: String(localized: "Containers")
        case .savedState: String(localized: "Saved State")
        case .webData: String(localized: "Web Data & Cookies")
        case .logs: String(localized: "Logs & Crash Reports")
        case .launchItems: String(localized: "Launch Agents & Daemons")
        case .extensions: String(localized: "Plug-ins & Extensions")
        case .receipts: String(localized: "Installer Receipts")
        case .sharedComponents: String(localized: "Shared Components")
        case .userData: String(localized: "Your Files")
        case .other: String(localized: "Other")
        }
    }

    var symbol: String {
        switch self {
        case .application: "app"
        case .applicationSupport: "folder"
        case .caches: "internaldrive"
        case .preferences: "slider.horizontal.3"
        case .containers: "shippingbox"
        case .savedState: "rectangle.stack"
        case .webData: "globe"
        case .logs: "doc.text"
        case .launchItems: "gearshape.2"
        case .extensions: "puzzlepiece.extension"
        case .receipts: "doc.badge.gearshape"
        case .sharedComponents: "square.stack.3d.up"
        case .userData: "person.crop.square"
        case .other: "ellipsis.circle"
        }
    }
}

/// One file/folder with a checkbox.
struct LeftoverRow: View {
    let item: LeftoverItem
    @Binding var isSelected: Bool
    var onKeep: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: $isSelected).labelsHidden().toggleStyle(.checkbox)
            Image(nsImage: IconCache.icon(for: item.url))
                .resizable()
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.url.lastPathComponent).lineLimit(1)
                Text(item.url.deletingLastPathComponent().abbreviatedPath)
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if item.risk == .sharedComponent {
                RowBadge(text: "Shared", color: .blue)
                    .help(Text("Another installed app or version may still use this."))
            } else if item.risk == .possibleUserData {
                RowBadge(text: "Your files?", color: .red)
                    .help(Text("May contain your own documents."))
            } else if item.confidence == .low {
                RowBadge(text: "Uncertain", color: .orange)
                    .help(Text("Weak match by name. Review before removing."))
            }
            if item.requiresAdmin {
                Image(systemName: "lock.fill")
                    .foregroundStyle(.secondary)
                    .help(Text("Requires administrator password"))
            }
            Text(item.size.formattedBytes)
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                .frame(minWidth: 70, alignment: .trailing)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            } label: {
                Image(systemName: "magnifyingglass.circle")
            }
            .buttonStyle(.borderless)
            .help(Text("Show in Finder"))
        }
        .contentShape(Rectangle())
        .help(Text(item.localizedReason))
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.path, forType: .string)
            }
            if let onKeep { Button("Always Keep", action: onKeep) }
        }
    }
}

extension LeftoverItem {
    var localizedReason: String {
        let explanation = matchKind.explanation.localized
        guard let detail, !detail.isEmpty else { return explanation }
        return "\(explanation) · \(detail)"
    }
}

extension String {
    /// Translates texts that come from the core library.
    var localized: String { Bundle.main.localizedString(forKey: self, value: self, table: nil) }
}

struct RowBadge: View {
    let text: LocalizedStringKey
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

/// Bottom action bar shared by app & orphan screens.
struct ActionBar: View {
    let selectedCount: Int
    let totalCount: Int
    let selectedBytes: Int64
    let buttonTitle: String
    let isWorking: Bool
    let action: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(selectedCount) of \(totalCount) selected").font(.callout)
                Text(selectedBytes.formattedBytes).font(.title3.weight(.semibold)).monospacedDigit()
            }
            Spacer()
            if isWorking { ProgressView().controlSize(.small).padding(.trailing, 6) }
            Button(role: .destructive, action: action) {
                Text(buttonTitle).frame(minWidth: 110)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.large)
            .disabled(selectedCount == 0 || isWorking)
            .keyboardShortcut(.delete, modifiers: .command)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }
}

struct SummaryView: View {
    let result: RemovalResult
    let onRemoveRemaining: (() -> Void)?
    let onDone: () -> Void

    @State private var restoreMessage: String?
    @State private var isRestored = false

    private var isClean: Bool { result.failures.isEmpty && result.remaining.isEmpty }
    /// The Trash still takes up the space, so don't claim it is free.
    private var freed: Int64 { result.mode == .trash ? result.deletedBytes : result.freedBytes }
    private var inTrash: Int64 { result.freedBytes - freed }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: isClean ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 48))
                .foregroundStyle(isClean ? .green : .orange)
            Text("\(result.removed.count) items removed").font(.title2.weight(.semibold))
            VStack(spacing: 4) {
                if freed > 0 { Text("\(freed.formattedBytes) freed") }
                if inTrash > 0 { Text("\(inTrash.formattedBytes) will be freed when you empty the Trash.") }
                if result.skippedAdmin > 0 {
                    Text("\(result.skippedAdmin) items requiring administrator privileges were skipped.")
                }
            }
            .font(.callout).foregroundStyle(.secondary)

            if !result.failures.isEmpty {
                pathList("Could not remove:", result.failures.map { ($0.url, $0.message.localized) })
            }
            if !result.remaining.isEmpty {
                pathList("Still there after a second scan:", result.remaining.map { ($0.url, $0.localizedReason) })
            }
            if isClean && AppModel.shared.management.suggestsRating {
                Button("Happy with it? Rate DeepUninstall", action: rate).buttonStyle(.link).font(.callout)
            }
            if let restoreMessage { Text(restoreMessage).font(.callout).foregroundStyle(.secondary) }

            HStack {
                if !result.trashed.isEmpty {
                    Button("Put Back", action: putBack).disabled(isRestored)
                        .help(Text("Moves the items from the Trash back to where they were."))
                }
                Spacer()
                if !result.remaining.isEmpty, let onRemoveRemaining, !isRestored {
                    Button("Remove These Too", action: onRemoveRemaining)
                }
                Button("Done", action: onDone).keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(28)
        .frame(width: 460)
    }

    private func rate() {
        onDone()
        Task {
            // One sheet has to be gone before the next can open.
            try? await Task.sleep(for: .milliseconds(600))
            AppModel.shared.management.feedback = .rating
        }
    }

    private func putBack() {
        let failed = Remover.restore(result.trashed).count
        isRestored = true
        // Files moved with the administrator password are not tracked.
        let missing = failed + result.removed.count - result.trashed.count
        restoreMessage = missing <= 0
            ? String(localized: "Everything was put back.")
            : String(localized: "\(result.trashed.count - failed) items were put back. Check the Trash for the others.")
    }

    private func pathList(_ title: LocalizedStringKey, _ rows: [(URL, String)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.callout.weight(.semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(rows, id: \.0) { url, message in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(url.abbreviatedPath).font(.caption).lineLimit(1).truncationMode(.middle)
                            Text(message).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 120)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}
