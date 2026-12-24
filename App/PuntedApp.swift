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
                #endif
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import Hands…") { model.chooseFiles() }.keyboardShortcut("o")
            }
        }
    }
}
