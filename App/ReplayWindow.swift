import AppKit
import SwiftUI

/// The replay, in its own window over the hand list so the list stays usable.
struct ReplayWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Group {
            if let detail = model.open { ReplayView(detail: detail).id(detail.row) }
            else { Color.clear }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
        .background(StaysInFront())
        // macOS may restore the window at launch, when there is no hand to show.
        .task { if model.open == nil { dismissWindow(id: "replay") } }
        // The hand belongs to the profile you just left.
        .onChange(of: model.profiles.currentID) { dismissWindow(id: "replay") }
        .onDisappear { model.open = nil }
    }
}

/// Keeps the window above the list while you click around in it, but not above other apps.
private struct StaysInFront: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            window?.level = .floating
            // Development screenshots are taken while the app is in the background.
            window?.hidesOnDeactivate = ProcessInfo.processInfo.environment["PUNTED_DB"] == nil
        }
    }
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}
