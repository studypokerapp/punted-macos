import PuntedCore
import PuntedStore
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var newTag = ""
    @Environment(\.openWindow) private var openWindow
    #if DEBUG
    @Environment(\.openSettings) private var openSettings
    #endif
    @State private var naming = false
    @State private var viewName = ""
    @State private var targeted = false

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 205, ideal: 215)
        } detail: {
            Group {
                if model.total == 0 { WelcomeView(targeted: targeted) { model.showImport() } }
                else { LibraryView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg)
            .navigationTitle(model.filter.game.map { "\($0.label) hands" } ?? "Punted")
            .navigationSubtitle(model.profiles.all.count > 1 ? model.profiles.current.name : "")
            .toolbar {
                ToolbarItem {
                    Button("Import", systemImage: "square.and.arrow.down") { model.showImport() }
                }
            }
        }
        .onChange(of: model.replayRequest) { openWindow(id: "replay") }
        #if DEBUG
        .task { if ProcessInfo.processInfo.environment["PUNTED_SETTINGS"] != nil { openSettings() } }
        #endif
        // With the replay open, picking another row shows that hand.
        .onChange(of: model.selection) { _, new in
            if let open = model.open, new.count == 1, let id = new.first, id != open.row { model.show(id) }
        }
        .dropDestination(for: URL.self) { urls, _ in model.open(urls); return true } isTargeted: { targeted = $0 }
        .overlay {
            if model.progress != nil || model.report != nil {
                ImportCard(progress: model.progress, report: model.report) { model.report = nil }
            } else if targeted && model.total > 0 {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent, lineWidth: 3).padding(6).allowsHitTesting(false)
            }
        }
        .alert("Punted", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK") {}
        } message: { Text(model.message ?? "") }
        .alert("Add shared hand?", isPresented: Binding(get: { model.incoming != nil }, set: { if !$0 { model.incoming = nil } })) {
            Button("Add to Library") { model.keepIncoming() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This file holds \(model.incoming?.count ?? 0) shared hand(s). Nothing is saved unless you add it.")
        }
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .filters: FilterView().environment(model)
            case .statistics: StatisticsView().environment(model)
            case .tags: TagsView().environment(model)
            case .addHand: AddHandView().environment(model)
            case .importing: ImportOptions().environment(model)
            case .profiles: ProfilesView().environment(model)
            }
        }
        .alert("New tag", isPresented: Binding(get: { !model.tagging.isEmpty }, set: { if !$0 { model.tagging = [] } })) {
            TextField("Name", text: $newTag)
            Button("Add") { model.addTag(newTag); newTag = "" }
            Button("Cancel", role: .cancel) { newTag = "" }
        } message: {
            Text("For \(model.tagging.count) selected hand(s)")
        }
        .alert("Save current filters", isPresented: $naming) {
            TextField("Name", text: $viewName)
            Button("Save") {
                if !viewName.isEmpty { model.attempt { try $0.saveView(viewName, model.filter) }; model.reload() }
                viewName = ""
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var sidebar: some View {
        List {
            Section("Game") {
                ForEach(model.games, id: \.self) { game in
                    Button { model.switchGame(game) } label: {
                        HStack {
                            Label(game.label, systemImage: "suit.club.fill")
                            Spacer()
                            Text((model.counts[game] ?? 0).formatted()).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .fontWeight(model.filter.game == game ? .semibold : .regular)
                    .listRowBackground(model.filter.game == game
                        ? RoundedRectangle(cornerRadius: 6).fill(Theme.accent.opacity(0.28)).padding(.horizontal, 8) : nil)
                }
            }
            Section("Library") {
                item("All hands", "suit.spade.fill", model.filter == model.filter.cleared()) { model.filter.cleared() }
                item("Favorites", "star.fill", model.filter.starredOnly) { model.scoped { $0.starredOnly = true } }
                item("Shared with me", "person.2.fill", model.filter.sharedOnly) { model.scoped { $0.sharedOnly = true } }
                // Adding hands by hand is still in progress, so it's shown but can't be used.
                HStack {
                    Label("Add Hand", systemImage: "plus.square").lineLimit(1)
                    Spacer(minLength: 4)
                    Text("In progress").font(.caption2).fixedSize()
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Theme.raised, in: Capsule())
                }
                .foregroundStyle(.secondary)
                .help("Adding hands yourself is in progress")
                Button { model.showImport() } label: {
                    Label("Import Hands…", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Section("Tags") {
                ForEach(model.tags, id: \.self) { tag in
                    item(tag, "tag.fill", model.filter.tags == [tag], tint: model.tagColor(tag)) { model.scoped { $0.tags = [tag] } }
                }
                Button("Manage tags…", systemImage: "tag") { model.sheet = .tags }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Section("Profiles") {
                ForEach(model.profiles.all) { profile in
                    let current = profile.id == model.profiles.currentID
                    Button { model.switchProfile(profile.id) } label: {
                        Label(profile.name, systemImage: current ? "person.crop.circle.fill" : "person.crop.circle")
                            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .fontWeight(current ? .semibold : .regular)
                    .listRowBackground(current ? RoundedRectangle(cornerRadius: 6).fill(Theme.raised).padding(.horizontal, 8) : nil)
                }
                Button("Manage profiles…", systemImage: "person.2.badge.gearshape") { model.sheet = .profiles }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Section {
                SettingsLink { Label("Settings…", systemImage: "gearshape").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
            }
            Section("Saved views") {
                ForEach(model.views) { view in
                    item(view.name, "bookmark", model.filter == applied(view)) { applied(view) }
                        .contextMenu { Button("Delete", role: .destructive) { model.attempt { try $0.deleteView(view.id) }; model.reload() } }
                }
                Button("Save current filters", systemImage: "plus") { naming = true }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
    }

    /// Views saved before a game was required keep the current one.
    private func applied(_ view: SavedView) -> HandFilter {
        var f = view.filter
        f.game = f.game ?? model.filter.game
        return f
    }

    private func item(_ title: String, _ icon: String, _ selected: Bool, tint: Color? = nil, _ filter: @escaping () -> HandFilter) -> some View {
        Button { model.filter = filter() } label: {
            Label { Text(title) } icon: {
                if let tint { Image(systemName: icon).foregroundStyle(tint) } else { Image(systemName: icon) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fontWeight(selected ? .semibold : .regular)
        .listRowBackground(selected ? RoundedRectangle(cornerRadius: 6).fill(Theme.raised).padding(.horizontal, 8) : nil)
    }
}
