import PuntedStore
import SwiftUI

extension AppModel {
    func tagColor(_ tag: String) -> Color { color(at: tagColors[tag] ?? 0) }
    func color(at index: Int) -> Color { Theme.tagColors[abs(index) % Theme.tagColors.count] }
}

struct TagDot: View {
    let color: Color
    var body: some View { Circle().fill(color).frame(width: 9, height: 9).accessibilityHidden(true) }

    /// For menus, which tint drawn shapes away but keep a picture's colours.
    @MainActor static func image(_ color: Color) -> Image {
        let fill = NSColor(color)
        let picture = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { frame in
            fill.setFill()
            NSBezierPath(ovalIn: frame).fill()
            return true
        }
        picture.isTemplate = false
        return Image(nsImage: picture)
    }
}

/// A tag as it appears on a hand.
struct TagChip: View {
    let tag: String
    let color: Color

    var body: some View {
        Text(tag).font(.caption.weight(.semibold)).lineLimit(1)
            .foregroundStyle(color)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
    }
}

struct ColorSwatches: View {
    let selected: Int
    let pick: (Int) -> Void

    var body: some View {
        HStack(spacing: 7) {
            ForEach(Theme.tagColors.indices, id: \.self) { i in
                Button { pick(i) } label: {
                    Circle().fill(Theme.tagColors[i]).frame(width: 18, height: 18)
                        .overlay { if i == selected { Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(Theme.bg) } }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain).help(Theme.tagColorNames[i])
                .accessibilityLabel(Theme.tagColorNames[i])
                .accessibilityAddTraits(i == selected ? .isSelected : [])
            }
        }
    }
}

/// Name and colour for a tag you don't have yet.
struct NewTagForm: View {
    let create: (String, Int) -> Void
    let cancel: () -> Void
    @State var color: Int
    @State private var name = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("New tag").font(.headline)
            TextField("Name", text: $name, prompt: Text("Name, e.g. bluff catch")).labelsHidden()
                .textFieldStyle(.roundedBorder).focused($typing).onSubmit(done)
            ColorSwatches(selected: color) { color = $0 }
            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                Button("Create", action: done).disabled(Library.tagName(name).isEmpty)
            }
        }
        .padding(12).frame(width: 260)
        .onAppear { typing = true }
    }

    private func done() {
        let tag = Library.tagName(name)
        if !tag.isEmpty { create(tag, color) }
    }
}

/// A dropdown of your tags: tick the ones for this hand. Making a new one is the last choice.
struct TagPicker: View {
    /// Passed in: table cells can be built without the environment, which crashes.
    let model: AppModel
    let id: Int
    let tags: [String]
    var compact = false
    @State private var open = false
    @State private var creating = false

    var body: some View {
        Button { creating = false; open.toggle() } label: {
            HStack(spacing: 4) {
                if tags.isEmpty { Text("Add tag").foregroundStyle(Theme.muted).lineLimit(1) }
                else { ForEach(tags, id: \.self) { TagChip(tag: $0, color: model.tagColor($0)) } }
                Image(systemName: "chevron.down").font(.caption2).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: compact ? .infinity : nil, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(tags.joined(separator: ", "))
        .popover(isPresented: $open, arrowEdge: .bottom) {
            if creating {
                NewTagForm(create: { tag, color in
                    model.createTag(tag, color: color)
                    model.setTag(id, tag, true)
                    creating = false
                }, cancel: { creating = false }, color: model.nextTagColor)
            } else { choices }
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 8) {
            let all = model.tagCounts.map(\.tag)
            if !all.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(all, id: \.self) { tag in
                            Toggle(isOn: Binding(get: { tags.contains(tag) }, set: { model.setTag(id, tag, $0) })) {
                                HStack(spacing: 6) { TagDot(color: model.tagColor(tag)); Text(tag) }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: min(CGFloat(all.count) * 23, 200))
                Divider()
            }
            Button { creating = true } label: {
                Label("New tag…", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(12).frame(width: 260)
    }
}

/// Your tags as menu items, with making a new one last.
struct TagMenuItems: View {
    let model: AppModel
    let ids: Set<Int>

    var body: some View {
        ForEach(model.tagCounts, id: \.tag) { entry in
            Button { model.addTag(entry.tag, to: ids) } label: {
                Label { Text(entry.tag) } icon: { TagDot.image(model.tagColor(entry.tag)) }
                    .labelStyle(.titleAndIcon)
            }
        }
        if !model.tagCounts.isEmpty { Divider() }
        Button("New tag…") { model.tagging = ids }
    }
}

/// The note for a hand, edited in place from the list.
struct NoteCell: View {
    let model: AppModel
    let id: Int
    let note: String
    @State private var open = false
    @State private var text = ""

    var body: some View {
        Button { text = note; open = true } label: {
            Text(note.isEmpty ? "Add note" : note.replacingOccurrences(of: "\n", with: " "))
                .foregroundStyle(note.isEmpty ? Theme.muted : Theme.text).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(note)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .trailing, spacing: 8) {
                TextEditor(text: $text).frame(width: 300, height: 110)
                Button("Done") { open = false }.keyboardShortcut(.return)
            }
            .padding(12)
            // Saves however the popover is closed.
            .onDisappear { if text != note { model.setNotes(id, text) } }
        }
    }
}

/// Copies the hand as a question for an AI chat. Opponents appear by position only.
struct AskAIButton: View {
    @Environment(AppModel.self) private var model
    let id: Int
    @State private var copied = false

    var body: some View {
        Button(copied ? "Copied" : "Ask AI", systemImage: copied ? "checkmark" : "sparkles") {
            guard model.copyForAI(id) else { return }
            copied = true
            Task { try? await Task.sleep(for: .seconds(2)); copied = false }
        }
        .labelStyle(.titleAndIcon)
        .help("Copy this hand as a question, then paste it into your AI chat")
    }
}
