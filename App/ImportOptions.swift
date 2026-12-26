import PuntedStore
import SwiftUI

/// The import window: pick or drop files, choose tags for their hands, then import.
struct ImportOptions: View {
    @Environment(AppModel.self) private var model
    @State private var tags: [String] = []
    /// Colours of the tags made here; they're only saved if you import.
    @State private var made: [String: Int] = [:]
    @State private var creating = false
    @State private var targeted = false
    /// Nil while the chosen files are being counted.
    @State private var hands: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(model.profiles.all.count > 1 ? "Import hands into “\(model.profiles.current.name)”" : "Import hands").font(.title3.bold())
            files
            tagging
            HStack {
                Text(summary).font(.callout).foregroundStyle(Theme.muted)
                Spacer()
                Button("Cancel", role: .cancel) { model.sheet = nil }.keyboardShortcut(.cancelAction)
                Button("Import", action: start)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.importing.isEmpty)
            }
        }
        .padding(18)
        .frame(width: 460)
        .dropDestination(for: URL.self) { urls, _ in model.open(urls); return true } isTargeted: { targeted = $0 }
        .task(id: model.importing) {
            hands = nil
            let urls = model.importing
            let count = await Task.detached { Library.countHands(urls) }.value
            if !Task.isCancelled { hands = count }
        }
    }

    private var summary: String {
        if model.importing.isEmpty { return "" }
        guard let hands else { return "Counting hands…" }
        return hands == 1 ? "1 hand" : "\(hands.formatted()) hands"
    }

    private var files: some View {
        VStack(spacing: 10) {
            if model.importing.isEmpty {
                Image(systemName: "square.and.arrow.down").font(.title).foregroundStyle(Theme.accent)
                Text("Drop files or folders here").font(.headline)
                Text("GGPoker hand histories (.txt, .zip or a folder)").font(.caption).foregroundStyle(Theme.muted)
                Button("Choose Files…") { model.chooseFiles() }
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(model.importing, id: \.self) { url in
                            HStack(spacing: 8) {
                                Image(systemName: url.hasDirectoryPath ? "folder" : "doc").foregroundStyle(Theme.muted)
                                Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Button("Remove", systemImage: "xmark.circle.fill") { model.importing.removeAll { $0 == url } }
                                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Theme.muted)
                            }
                        }
                    }
                }
                .frame(height: min(CGFloat(model.importing.count) * 24, 120))
                Button("Add More Files…") { model.chooseFiles() }.controlSize(.small)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(targeted ? Theme.accent.opacity(0.1) : Theme.bg, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(targeted ? Theme.accent : Theme.line, style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])))
    }

    private var tagging: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tags for these hands (optional)").font(.headline)
            Flow(spacing: 5) {
                ForEach(choices, id: \.self) { tag in
                    Toggle(isOn: Binding(
                        get: { tags.contains(tag) },
                        set: { on in if on { tags.append(tag) } else { tags.removeAll { $0 == tag } } })) {
                        HStack(spacing: 5) {
                            TagDot(color: made[tag].map(model.color(at:)) ?? model.tagColor(tag))
                            Text(tag)
                        }
                    }
                    .toggleStyle(ChipStyle())
                }
                Button("New tag…", systemImage: "plus") { creating = true }
                    .labelStyle(.titleAndIcon).controlSize(.small)
                    .popover(isPresented: $creating, arrowEdge: .bottom) {
                        NewTagForm(create: { tag, color in
                            if !model.tagCounts.contains(where: { $0.tag == tag }) { made[tag] = color }
                            if !tags.contains(tag) { tags.append(tag) }
                            creating = false
                        }, cancel: { creating = false }, color: (model.tagCounts.count + made.count) % Library.tagColorCount)
                    }
            }
            Text("Every hand in these files gets the tags, including ones already in your library.")
                .font(.caption).foregroundStyle(Theme.muted)
        }
    }

    /// Your tags, then the new ones typed here.
    private var choices: [String] {
        let known = model.tagCounts.map(\.tag)
        return known + tags.filter { !known.contains($0) }
    }

    private func start() {
        guard !model.importing.isEmpty else { return }
        for tag in tags { if let color = made[tag] { model.createTag(tag, color: color) } }
        let urls = model.importing
        model.sheet = nil
        model.startImport(urls, tags: tags)
    }
}
