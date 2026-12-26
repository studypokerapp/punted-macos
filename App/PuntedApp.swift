import PuntedCore
import PuntedStore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let punted = UTType(exportedAs: "app.punted.hands")
}

@main
struct PuntedApp: App {
    @State private var model = AppModel()
    @State private var updates = Updates()

    init() { Reports.apply() }

    var body: some Scene {
        Window("Punted", id: "main") {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .frame(minWidth: 1000, minHeight: 640)
                .onOpenURL { model.open([$0]) }
                #if DEBUG
                .task { await Snapshot.run(model) }
                .defaultAppStorage(Snapshot.defaults)
                #endif
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updates.check() }.disabled(!updates.available)
            }
            CommandGroup(replacing: .newItem) {
                Button("Add Hand (in progress)") {}.disabled(true)
                Button("Import Hands…") { model.showImport() }.keyboardShortcut("o")
            }
            CommandGroup(after: .sidebar) { StatisticsMenuItem() }
            CommandMenu("Game") {
                ForEach(Array(model.games.enumerated()), id: \.element) { index, game in
                    Button(game.label) { model.switchGame(game) }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                }
            }
            CommandMenu("Profiles") {
                ForEach(model.profiles.all) { profile in
                    Toggle(profile.name, isOn: Binding(get: { profile.id == model.profiles.currentID },
                                                       set: { _ in model.switchProfile(profile.id) }))
                }
                Divider()
                Button("Manage Profiles…") { model.sheet = .profiles }
            }
            CommandMenu("Tags") {
                Button("Manage Tags…") { model.sheet = .tags }.keyboardShortcut("t")
                Menu("Add Tag to Selected Hands") {
                    TagMenuItems(model: model, ids: model.checked.isEmpty ? model.selection : model.checked)
                }
                .disabled(model.selection.isEmpty && model.checked.isEmpty)
                if !model.tagCounts.isEmpty {
                    Divider()
                    Section("Show hands tagged") {
                        ForEach(model.tagCounts, id: \.tag) { entry in Button(entry.tag) { model.showTag(entry.tag) } }
                    }
                }
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .environment(updates)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                #if DEBUG
                .defaultAppStorage(Snapshot.defaults)
                #endif
        }

        Window("Replay", id: "replay") {
            ReplayWindow()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .frame(minWidth: 800, minHeight: 560)
                #if DEBUG
                .defaultAppStorage(Snapshot.defaults)
                #endif
        }
        .defaultSize(width: 960, height: 640)
        .defaultPosition(.trailing)
        .commandsRemoved()
    }
}

/// The same choice as in Settings, within reach of the keyboard.
private struct StatisticsMenuItem: View {
    @AppStorage("showStats") private var showStats = false

    var body: some View {
        Toggle("Always Show Statistics", isOn: $showStats).keyboardShortcut("s", modifiers: [.command, .shift])
    }
}
