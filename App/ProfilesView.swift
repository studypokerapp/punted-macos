import PuntedStore
import SwiftUI

/// Add, switch, rename and delete profiles.
struct ProfilesView: View {
    @Environment(AppModel.self) private var model
    @State private var newName = ""
    @State private var renaming: Profile?
    @State private var name = ""
    @State private var deleting: Profile?
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Profiles").font(.title3.bold())
                Text("Each profile has its own hands, tags and saved views.").font(.caption).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            HStack {
                TextField("New profile", text: $newName, prompt: Text("New profile, e.g. test data"))
                    .labelsHidden().textFieldStyle(.roundedBorder).focused($typing).onSubmit(add)
                Button("Add profile", systemImage: "plus", action: add).disabled(newName.allSatisfy(\.isWhitespace))
            }
            .padding(.horizontal, 14).padding(.bottom, 12)
            Divider()
            List(model.profiles.all) { profile in
                HStack {
                    Label(profile.name, systemImage: "person.crop.circle")
                    Spacer()
                    if profile.id == model.profiles.currentID { Text("In use").foregroundStyle(Theme.muted) }
                    else { Button("Switch") { model.switchProfile(profile.id); model.sheet = nil } }
                    Button("Rename", systemImage: "pencil") { name = profile.name; renaming = profile }.labelStyle(.iconOnly)
                    Button("Delete", systemImage: "trash") { deleting = profile }.labelStyle(.iconOnly)
                        .disabled(profile.isMain || profile.id == model.profiles.currentID)
                        .help(profile.isMain ? "The first profile can't be deleted"
                              : profile.id == model.profiles.currentID ? "Switch to another profile first" : "Delete")
                }
                .padding(.vertical, 2)
            }
            Divider()
            HStack {
                Spacer()
                Button("Done") { model.sheet = nil }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(width: 480, height: 380)
        .onAppear { typing = true }
        .alert("Rename profile", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $name)
            Button("Rename") { if let profile = renaming { model.renameProfile(profile.id, to: name) } }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) { if let profile = deleting { model.deleteProfile(profile.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("All hands, tags and notes in this profile are removed for good.") }
    }

    private func add() {
        if model.addProfile(newName) { newName = ""; model.sheet = nil }
    }
}
