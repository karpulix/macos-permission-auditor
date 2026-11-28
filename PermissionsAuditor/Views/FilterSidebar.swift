import SwiftUI

/// Collapsible left sidebar with the filter controls: match mode, show-denied,
/// per-category service checkboxes, reset (LOGIC §7.1, §7.4).
/// The split-view sidebar carries the system Liquid Glass material automatically.
struct FilterSidebar: View {
    @Bindable var store: PermissionsStore

    var body: some View {
        List {
            Section("Options") {
                Picker("Origin", selection: $store.originFilter) {
                    ForEach(PermissionsStore.OriginFilter.allCases) { f in
                        Text(f.label).tag(f)
                    }
                }

                Picker("Presence", selection: $store.presenceFilter) {
                    ForEach(PermissionsStore.PresenceFilter.allCases) { f in
                        Text(f.label).tag(f)
                    }
                }

                Picker("Match", selection: $store.filterMode) {
                    ForEach(PermissionsStore.FilterMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Denied", selection: $store.showDenied) {
                    Text("Show").tag(true)
                    Text("Hide").tag(false)
                }
                .pickerStyle(.segmented)
            }

            if store.availableCategories.isEmpty {
                Section {
                    Text("No permissions to filter.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                ForEach(store.availableCategories, id: \.category) { group in
                    Section(group.category.title) {
                        ForEach(group.services, id: \.service) { info in
                            serviceRow(info)
                        }
                    }
                }
            }
        }
        .navigationTitle("Filter")
        .safeAreaInset(edge: .bottom) { resetBar }
    }

    private func serviceRow(_ info: ServiceInfo) -> some View {
        Toggle(isOn: binding(for: info.service)) {
            HStack(spacing: 8) {
                Image(systemName: info.symbol)
                    .foregroundStyle(info.category.color)
                    .frame(width: 18)
                Text(info.displayName)
            }
        }
        .toggleStyle(.checkbox)
    }

    private var resetBar: some View {
        VStack(spacing: 0) {
            Divider()
            Button {
                store.resetFilters()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.uturn.backward")
                    Text("Reset Filters")
                    if store.activeFilterCount > 0 {
                        Text("\(store.activeFilterCount)")
                            .font(.caption2.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(.red)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.white, in: Capsule())
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .tint(.accentColor)
            .disabled(store.activeFilterCount == 0)
            .padding(10)
        }
        .background(.bar)
    }

    private func binding(for service: String) -> Binding<Bool> {
        Binding(
            get: { store.selectedServices.contains(service) },
            set: { _ in store.toggleService(service) }
        )
    }
}
