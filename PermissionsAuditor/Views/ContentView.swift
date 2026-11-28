import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var store = PermissionsStore()

    var body: some View {
        Group {
            if store.fdaGranted {
                mainView
            } else {
                OnboardingView { await store.refresh() }
            }
        }
        .task { await store.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Light auto-refresh on window focus (LOGIC §7.6).
            if store.fdaGranted && !store.isLoading {
                Task { await store.refresh() }
            }
        }
    }

    // MARK: - Main

    private var mainView: some View {
        NavigationSplitView {
            FilterSidebar(store: store)
                .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 360)
        } detail: {
            content
                .navigationTitle(Bundle.main.displayName)
                .searchable(text: $store.searchText, placement: .toolbar, prompt: "Search apps")
                .toolbar { toolbarContent }
                .alert(
                    store.pendingReset?.title ?? "",
                    isPresented: Binding(get: { store.pendingReset != nil },
                                         set: { if !$0 { store.cancelReset() } }),
                    presenting: store.pendingReset
                ) { action in
                    Button("Reset", role: .destructive) { Task { await store.confirmReset(action) } }
                    Button("Cancel", role: .cancel) { store.cancelReset() }
                } message: { action in
                    Text(action.message)
                }
                .alert(
                    "Reset Result",
                    isPresented: Binding(get: { store.resetReport != nil },
                                         set: { if !$0 { store.resetReport = nil } }),
                    presenting: store.resetReport
                ) { _ in
                    Button("OK") { store.resetReport = nil }
                } message: { report in
                    Text(report)
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !store.filteredApps.isEmpty {
            List(store.filteredApps) { app in
                AppRow(app: app, store: store)
            }
            .listStyle(.inset)
            .safeAreaInset(edge: .bottom) { statusBar }
        } else if store.isLoading && store.apps.isEmpty {
            // First load in progress — don't claim there are no permissions.
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .bottom) { statusBar }
        } else {
            ContentUnavailableView {
                Label(store.apps.isEmpty ? "No Granted Permissions" : "No Matches",
                      systemImage: store.apps.isEmpty ? "checkmark.shield" : "line.3.horizontal.decrease.circle")
            } description: {
                Text(store.apps.isEmpty
                     ? "No applications have privacy permissions recorded."
                     : "No apps match the current filter.")
            }
            .safeAreaInset(edge: .bottom) { statusBar }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            if !store.selectedApps.isEmpty {
                Button(role: .destructive) {
                    store.requestFlushSelected()
                } label: {
                    Label("Flush \(store.selectedApps.count)", systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.small)

                Button("Clear") { store.clearSelection() }
                    .controlSize(.small)

                Divider().frame(height: 14)
            }

            if store.isLoading && store.apps.isEmpty {
                ProgressView().controlSize(.small)
                Text("Loading…")
            } else {
                Text("\(store.filteredApps.count) apps · \(store.totalVisibleGrants) permissions")
                if store.isLoading {
                    ProgressView().controlSize(.small)
                }
            }
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(.bar)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup {
            Menu {
                Picker("Sort by", selection: $store.sortOrder) {
                    ForEach(PermissionsStore.SortOrder.allCases) { order in
                        Text(order.label).tag(order)
                    }
                }
            } label: {
                Label("Sort", systemImage: "arrow.up.arrow.down")
            }

            Menu {
                Button("Export as CSV…") { export(.csv) }
                Button("Export as JSON…") { export(.json) }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .disabled(store.filteredApps.isEmpty)

            Button {
                Task { await store.refresh() }
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .disabled(store.isLoading)
        }
    }

    // MARK: - Export

    private enum ExportFormat {
        case csv, json
        var ext: String { self == .csv ? "csv" : "json" }
        var type: UTType { self == .csv ? .commaSeparatedText : .json }
    }

    private func export(_ format: ExportFormat) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = Exporter.defaultFileName(ext: format.ext)
        panel.allowedContentTypes = [format.type]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            switch format {
            case .csv:
                try Exporter.csv(store.filteredApps).write(to: url, atomically: true, encoding: .utf8)
            case .json:
                try Exporter.json(store.filteredApps).write(to: url)
            }
        } catch {
            NSSound.beep()
        }
    }
}

#Preview {
    ContentView()
}
