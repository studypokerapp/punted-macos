import PuntedStore
import SwiftUI

/// Every tag you have used: see its hands, rename it or delete it.
struct TagsView: View {
    @Environment(AppModel.self) private var model
    @State private var renaming: String?
    @State private var name = ""
    @State private var deleting: String?
    @State private var newTag = ""
    @State private var coloring: String?
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            Text("Your tags").font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading).padding(14)
            HStack {
                TextField("New tag", text: $newTag, prompt: Text("New tag, e.g. bluff catch"))
                    .labelsHidden().textFieldStyle(.roundedBorder).focused($typing).onSubmit(add)
                Button("Add tag", systemImage: "plus", action: add).disabled(newTag.allSatisfy(\.isWhitespace))
            }
            .padding(.horizontal, 14).padding(.bottom, 12)
            Divider()
            if model.tagCounts.isEmpty {
                ContentUnavailableView {
                    Label("No tags yet", systemImage: "tag")
                } description: {
                    Text("Add one above, then put it on hands from the list.")
                }
                .frame(maxHeight: .infinity)
            } else {
                List(model.tagCounts, id: \.tag) { entry in
                    HStack {
                        Button { coloring = entry.tag } label: {
                            Circle().fill(model.tagColor(entry.tag)).frame(width: 14, height: 14).contentShape(Circle())
                        }
                        .buttonStyle(.plain).help("Change colour").accessibilityLabel("Colour of \(entry.tag)")
                        .popover(isPresented: Binding(get: { coloring == entry.tag }, set: { if !$0 { coloring = nil } })) {
                            ColorSwatches(selected: model.tagColors[entry.tag] ?? 0) { model.setTagColor(entry.tag, $0); coloring = nil }
                                .padding(12)
                        }
                        TagChip(tag: entry.tag, color: model.tagColor(entry.tag))
                        Spacer()
                        Text(entry.games.isEmpty ? "No hands yet"
                             : entry.games.sorted { $0.key.label < $1.key.label }.map { "\($0.value) \($0.key.label)" }.joined(separator: ", "))
                            .foregroundStyle(Theme.muted).monospacedDigit()
                        Button("Show hands") { model.showTag(entry.tag) }.disabled(entry.games.isEmpty)
                        Button("Rename", systemImage: "pencil") { name = entry.tag; renaming = entry.tag }.labelStyle(.iconOnly)
                        Button("Delete", systemImage: "trash") { deleting = entry.tag }.labelStyle(.iconOnly)
                    }
                    .padding(.vertical, 2)
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Done") { model.sheet = nil }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(width: 560, height: 420)
        .onAppear { typing = true }
        .alert("Rename tag", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $name)
            Button("Rename") { if let old = renaming { model.changeTags { try $0.renameTag(old, to: name) } } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Using another tag's name merges the two.") }
        .alert("Delete this tag?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) { if let tag = deleting { model.changeTags { try $0.deleteTag(tag) } } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("“\(deleting ?? "")” is removed from every hand. The hands themselves are kept.") }
    }
    private func add() {
        model.createTag(newTag)
        newTag = ""
        typing = true
    }
}
