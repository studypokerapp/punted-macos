import PuntedCore
import PuntedStore
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var showFilters = true
    @State private var naming = false
    @State private var viewName = ""

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 170, ideal: 190)
        } detail: {
            Group {
                if let detail = model.open { ReplayView(detail: detail).id(detail.row) }
                else { LibraryView() }
            }
            .background(Theme.bg)
            .inspector(isPresented: .constant(showFilters && model.open == nil)) {
                FilterView().inspectorColumnWidth(min: 240, ideal: 260, max: 320)
            }
            .toolbar {
                if model.open != nil {
                    ToolbarItem(placement: .navigation) {
                        Button("Hands", systemImage: "chevron.left") { model.open = nil }.keyboardShortcut(.escape, modifiers: [])
                    }
                }
                ToolbarItemGroup {
                    Button("Import", systemImage: "square.and.arrow.down") { model.chooseFiles() }
                    if model.open == nil {
                        Button("Filters", systemImage: "line.3.horizontal.decrease.circle") { showFilters.toggle() }
                    }
                }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in model.open(urls); return true }
        .overlay(alignment: .bottom) {
            if let progress = model.progress {
                ProgressView("Importing…", value: progress).padding().frame(width: 320)
                    .background(Theme.raised, in: RoundedRectangle(cornerRadius: 10)).padding()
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
            Section("Library") {
                item("All hands", "suit.spade.fill", model.filter == HandFilter()) { HandFilter() }
                item("Starred", "star.fill", model.filter.starredOnly) { var f = HandFilter(); f.starredOnly = true; return f }
                item("Shared with me", "person.2.fill", model.filter.sharedOnly) { var f = HandFilter(); f.sharedOnly = true; return f }
            }
            if !model.tags.isEmpty {
                Section("Tags") {
                    ForEach(model.tags, id: \.self) { tag in
                        item(tag, "tag", model.filter.tags == [tag]) { var f = HandFilter(); f.tags = [tag]; return f }
                    }
                }
            }
            Section("Saved views") {
                ForEach(model.views) { view in
                    item(view.name, "bookmark", model.filter == view.filter) { view.filter }
                        .contextMenu { Button("Delete", role: .destructive) { model.attempt { try $0.deleteView(view.id) }; model.reload() } }
                }
                Button("Save current filters", systemImage: "plus") { naming = true }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
    }

    private func item(_ title: String, _ icon: String, _ selected: Bool, _ filter: @escaping () -> HandFilter) -> some View {
        Button { model.filter = filter(); model.open = nil } label: {
            Label(title, systemImage: icon).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fontWeight(selected ? .semibold : .regular)
        .listRowBackground(selected ? RoundedRectangle(cornerRadius: 6).fill(Theme.raised).padding(.horizontal, 8) : nil)
    }
}
