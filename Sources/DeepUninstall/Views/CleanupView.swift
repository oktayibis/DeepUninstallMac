import AppKit
import DeepUninstallCore
import SwiftUI

extension CleanupGroup {
    var title: LocalizedStringKey {
        switch self {
        case .appCaches: "App Caches"
        case .logs: "Logs"
        case .xcode: "Xcode"
        case .simulators: "Simulators"
        case .developer: "Developer Tools"
        case .installers: "Installers in Downloads"
        case .backups: "iPhone & iPad Backups"
        case .largeFiles: "Large Files"
        case .trash: "Trash"
        }
    }

    var explanation: LocalizedStringKey {
        switch self {
        case .appCaches: "Apps create these again when they need them."
        case .logs: "Records for troubleshooting. Not needed by your apps."
        case .xcode: "Build data is created again. The newest device support and your archives are not selected."
        case .simulators: "Deleting a simulator also deletes the apps and data in it."
        case .developer: "Packages are downloaded again with the next build or install."
        case .installers: "Usually not needed once the app is installed."
        case .backups: "Deleted backups can't be recovered unless you have a copy."
        case .largeFiles: "Your own files over 500 MB. Only remove what you know."
        case .trash: "Deleted permanently when you remove them here."
        }
    }

    var symbol: String {
        switch self {
        case .appCaches: "internaldrive"
        case .logs: "doc.text"
        case .xcode: "hammer"
        case .simulators: "iphone"
        case .developer: "terminal"
        case .installers: "shippingbox"
        case .backups: "externaldrive"
        case .largeFiles: "doc.zipper"
        case .trash: "trash"
        }
    }
}

struct CleanupView: View {
    let model: AppModel
    @State private var expanded = Set<CleanupGroup>()
    @State private var isRemoving = false
    @State private var result: RemovalResult?

    private var cleanup: CleanupModel { model.cleanup }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if !cleanup.hasScanned {
                start
            } else if cleanup.items.isEmpty && !cleanup.isScanning {
                ContentUnavailableView("Nothing to clean up", systemImage: "sparkles")
            } else {
                list
            }
            if cleanup.hasScanned {
                Divider()
                ActionBar(
                    selectedCount: cleanup.selected.count, totalCount: cleanup.items.count,
                    selectedBytes: cleanup.selectedItems.reduce(0) { $0 + $1.size },
                    buttonTitle: String(localized: "Remove Selected"), isWorking: isRemoving || cleanup.isScanning, action: clean
                )
            }
        }
        .sheet(item: $result) { result in
            SummaryView(result: result, onRemoveRemaining: nil) {
                self.result = nil
                scan()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Clean Up").font(.title2.weight(.semibold))
                ProgressView(value: Double(max(0, cleanup.totalSpace - cleanup.freeSpace)), total: Double(max(1, cleanup.totalSpace)))
                    .frame(maxWidth: 360)
                Text("\(cleanup.freeSpace.formattedBytes) of \(cleanup.totalSpace.formattedBytes) available")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if cleanup.isScanning {
                ProgressView().controlSize(.small)
            } else if cleanup.hasScanned {
                Button(action: scan) { Label("Rescan", systemImage: "arrow.clockwise") }
            }
        }
        .padding(20)
    }

    private var start: some View {
        VStack(spacing: 14) {
            Image(systemName: "sparkles").font(.system(size: 48, weight: .light)).foregroundStyle(.tint)
            Text("Find files you don't need").font(.title2.weight(.semibold))
            Text("Scanning changes nothing. You see everything first and decide what goes.")
                .foregroundStyle(.secondary)
            Button("Scan", action: scan)
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
            Text("To uninstall an app, select it in the sidebar or drop it here.")
                .font(.callout).foregroundStyle(.tertiary).padding(.top, 12)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        List {
            ForEach(cleanup.groups, id: \.0) { group, items in
                DisclosureGroup(isExpanded: expandedBinding(group)) {
                    ForEach(items) { item in
                        CleanupRow(item: item, isSelected: itemBinding(item.id)) { cleanup.keep(item, exclusions: model.exclusions) }
                    }
                } label: {
                    groupLabel(group, items)
                }
            }
            if !model.hasFullDiskAccess {
                Label("Turn on Full Disk Access to include Downloads, large files, backups and the Trash.", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .listStyle(.inset)
    }

    private func groupLabel(_ group: CleanupGroup, _ items: [CleanupItem]) -> some View {
        let chosen = items.filter { cleanup.selected.contains($0.id) }.reduce(0) { $0 + $1.size }
        return HStack(spacing: 10) {
            Toggle("", isOn: groupBinding(items)).labelsHidden().toggleStyle(.checkbox)
            Image(systemName: group.symbol).foregroundStyle(.tint).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(group.title).font(.body.weight(.medium))
                Text(group.explanation).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                Text(items.reduce(0) { $0 + $1.size }.formattedBytes).monospacedDigit()
                if chosen > 0 {
                    Text("\(chosen.formattedBytes) selected").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func expandedBinding(_ group: CleanupGroup) -> Binding<Bool> {
        Binding(get: { expanded.contains(group) }, set: { if $0 { expanded.insert(group) } else { expanded.remove(group) } })
    }

    private func itemBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { cleanup.selected.contains(id) }, set: { if $0 { cleanup.selected.insert(id) } else { cleanup.selected.remove(id) } })
    }

    /// Covers the safe items, or everything in groups of personal files. Caches in use, edit
    /// histories and e.g. archives next to build data have to be ticked one by one.
    private func groupBinding(_ items: [CleanupItem]) -> Binding<Bool> {
        let safe = items.filter { $0.note == nil }
        let ids = (safe.isEmpty ? items.filter { $0.note == .review } : safe).map(\.id)
        return Binding(
            get: { !ids.isEmpty && ids.allSatisfy(cleanup.selected.contains) },
            set: { on in if on { cleanup.selected.formUnion(ids) } else { cleanup.selected.subtract(items.map(\.id)) } }
        )
    }

    private func scan() {
        let groups = CleanupGroup.allCases.filter { model.management.isOn(Feature.cleanup($0)) }
        Task { await cleanup.scan(groups, includePersonalFolders: model.hasFullDiskAccess, exclusions: model.exclusions) }
    }

    private func clean() {
        Task {
            isRemoving = true
            defer { isRemoving = false }
            if let r = await UninstallWorkflow.clean(cleanup.selectedItems) { result = r }
        }
    }
}

private struct CleanupRow: View {
    let item: CleanupItem
    @Binding var isSelected: Bool
    let onKeep: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: $isSelected).labelsHidden().toggleStyle(.checkbox)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 6) {
                    if let detail = item.detail { Text(detail).layoutPriority(1) }
                    Text(item.url.deletingLastPathComponent().abbreviatedPath).foregroundStyle(.tertiary).truncationMode(.middle)
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            switch item.note {
            case .inUse:
                RowBadge(text: "In use", color: .orange).help(Text("Quit the app before removing this."))
            case .localHistory:
                RowBadge(text: "Local History", color: .red)
                    .help(Text("Contains the edit history of your code, which can't be created again."))
            case .review, nil:
                EmptyView()
            }
            Text(item.size.formattedBytes)
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                .frame(minWidth: 70, alignment: .trailing)
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: {
                Image(systemName: "magnifyingglass.circle")
            }
            .buttonStyle(.borderless)
            .help(Text("Show in Finder"))
        }
        .help(Text(verbatim: item.url.path))
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Always Keep", action: onKeep)
        }
    }
}
