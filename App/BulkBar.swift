import PuntedStore
import SwiftUI

/// Above the list: choosing hands, and what to do with the chosen ones. Always there, so the list never jumps.
struct BulkBar: View {
    @Environment(AppModel.self) private var model
    @State private var deleting = false

    var body: some View {
        let chosen = model.checked.count
        let onPage = model.listed.count { model.checked.contains($0.id) }
        HStack(spacing: 10) {
            Button { model.checkPage(onPage < model.listed.count) } label: {
                Label(onPage == 0 ? "Select page" : chosen.formatted() + " selected",
                      systemImage: onPage == 0 ? (chosen == 0 ? "square" : "minus.square") : onPage < model.listed.count ? "minus.square.fill" : "checkmark.square.fill")
            }
            .buttonStyle(.plain).foregroundStyle(chosen == 0 ? Theme.muted : Theme.text)
            .help("Tick or untick every hand on this page")

            if chosen < model.rows.count {
                Button("Select all \(model.rows.count.formatted())\(model.filter.activeCount > 0 ? " filtered" : "")") { model.checkAll() }
                    .buttonStyle(.link)
            }
            if chosen > 0 { Button("Clear selection") { model.checked = [] }.buttonStyle(.link) }
            Spacer()
            if chosen > 0 {
                Button("Favorite", systemImage: "star.fill") { model.favorite(model.checked, true) }
                Button("Unfavorite", systemImage: "star.slash") { model.favorite(model.checked, false) }
                Menu {
                    TagMenuItems(model: model, ids: model.checked)
                } label: {
                    Label("Tag", systemImage: "tag").labelStyle(.titleAndIcon)
                }
                .fixedSize()
                Button("Share (in progress)", systemImage: "square.and.arrow.up") {}
                    .disabled(true).help("Sharing is in progress")
                Button("Delete…", systemImage: "trash", role: .destructive) { deleting = true }
            }
        }
        .frame(height: 24)
        .confirmationDialog("Delete \(chosen.formatted()) \(chosen == 1 ? "hand" : "hands")?", isPresented: $deleting) {
            Button("Delete", role: .destructive) { model.delete(model.checked) }
        } message: {
            Text("Their notes and tags are deleted too. This can't be undone.")
        }
    }
}
