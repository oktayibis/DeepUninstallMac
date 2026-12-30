import DeepUninstallCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel
    @Bindable private var management: AppManagement
    @State private var isDropTargeted = false
    @AppStorage("onboardingDismissed") private var onboardingDismissed = false

    init(model: AppModel) {
        self.model = model
        management = model.management
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 250, ideal: 290, max: 400)
        } detail: {
            detail
        }
        .overlay {
            if isDropTargeted { DropOverlay() }
        }
        .dropDestination(for: URL.self) { urls, _ in
            model.open(urls)
        } isTargeted: { isDropTargeted = $0 }
        .task {
            if !model.hasFullDiskAccess && !onboardingDismissed { model.showOnboarding = true }
            await model.loadApps()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshPermissions()
        }
        .sheet(isPresented: $model.showOnboarding) {
            OnboardingView(model: model) { onboardingDismissed = true }
        }
        .sheet(item: $management.feedback) { topic in
            FeedbackView(management: management, draft: FeedbackDraft(topic: topic))
        }
        .sheet(isPresented: Binding(get: { !management.news.isEmpty && !model.showOnboarding }, set: { if !$0 { management.news = [] } })) {
            WhatsNewView(releases: management.news) { management.news = [] }
        }
    }

    @ViewBuilder private var detail: some View {
        switch model.selection {
        case .app(let id):
            if let app = model.app(withID: id) {
                LeftoverDetailView(app: app, model: model).id(id)
            } else {
                CleanupView(model: model)
            }
        case .cleanup, nil:
            CleanupView(model: model)
        case .orphans:
            OrphansView(model: model)
        case .maintenance:
            MaintenanceView(management: model.management)
        }
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @Bindable var model: AppModel

    var body: some View {
        List(selection: $model.selection) {
            Section {
                Label("Clean Up", systemImage: "sparkles")
                    .tag(SidebarItem.cleanup)
                if model.management.isOn(Feature.orphans) {
                    Label("Orphaned Files", systemImage: "questionmark.folder")
                        .tag(SidebarItem.orphans)
                }
                if model.management.isOn(Feature.maintenance) {
                    Label("Maintenance", systemImage: "wrench.and.screwdriver")
                        .tag(SidebarItem.maintenance)
                }
            }
            Section {
                ForEach(model.filteredApps) { app in
                    AppRow(app: app, size: model.appSizes[app.id])
                        .tag(SidebarItem.app(app.id))
                }
            } header: {
                Text("Applications (\(model.filteredApps.count))")
            }
        }
        .searchable(text: $model.searchText, placement: .sidebar, prompt: Text("Search apps"))
        .overlay {
            if model.isLoadingApps && model.apps.isEmpty { ProgressView() }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                if let version = model.management.offeredVersion { UpdateBanner(management: model.management, version: version) }
                if !model.hasFullDiskAccess { PermissionBanner(model: model) }
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Picker(selection: $model.sortOrder) {
                    ForEach(AppSortOrder.allCases) { Text($0.title).tag($0) }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
                .pickerStyle(.menu)
                .help(Text("Sort applications"))

                Button {
                    Task { await model.loadApps() }
                } label: {
                    Label("Reload", systemImage: "arrow.clockwise")
                }
                .help(Text("Reload applications"))

                if model.management.canGiveFeedback {
                    Button {
                        model.management.feedback = .problem
                    } label: {
                        Label("Send Feedback", systemImage: "bubble.left")
                    }
                    .help(Text("Send Feedback"))
                }
            }
        }
    }
}

struct AppRow: View {
    let app: AppInfo
    let size: Int64?

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: IconCache.icon(for: app.url))
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).lineLimit(1)
                if let version = app.version {
                    Text(version).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let size {
                Text(size.formattedBytes).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

struct PermissionBanner: View {
    let model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Full Disk Access is off", systemImage: "exclamationmark.shield")
                .font(.callout.weight(.semibold))
            Text("Some leftovers can't be found without it.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Grant Access…") { model.showOnboarding = true }
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .padding(8)
    }
}

// MARK: - Drop

struct DropOverlay: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            VStack(spacing: 12) {
                Image(systemName: "trash.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.tint)
                Text("Drop to scan for leftovers").font(.title3.weight(.medium))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.tint, lineWidth: 3).padding(6))
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

// MARK: - Onboarding

struct OnboardingView: View {
    let model: AppModel
    let onDismiss: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield")
                .font(.system(size: 52))
                .foregroundStyle(.tint)
            Text("Allow Full Disk Access")
                .font(.title2.weight(.semibold))
            Text("Apps store data in protected folders such as ~/Library/Containers. DeepUninstall needs Full Disk Access to find and remove them. Nothing is ever deleted without your confirmation.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                Label("Open System Settings ▸ Privacy & Security ▸ Full Disk Access", systemImage: "1.circle")
                Label("Turn on DeepUninstall (use + to add it if missing)", systemImage: "2.circle")
                Label("Come back here – access is detected automatically", systemImage: "3.circle")
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))

            if model.hasFullDiskAccess {
                Label("Full Disk Access granted", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            }

            HStack {
                Button("Continue Without") { onDismiss(); dismiss() }
                Spacer()
                if model.hasFullDiskAccess {
                    Button("Done") { onDismiss(); dismiss() }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Open System Settings") { model.openFullDiskAccessSettings() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(28)
        .frame(width: 500)
        .onReceive(Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()) { _ in
            model.refreshPermissions()
        }
    }
}
