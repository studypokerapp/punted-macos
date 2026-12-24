import PuntedCore
import PuntedStore
import SwiftUI
import UniformTypeIdentifiers

struct ShareMenu: View {
    @Environment(AppModel.self) private var model
    let detail: HandDetail
    let step: Int
    let replay: Replay
    let amounts: Amounts
    @AppStorage("shareNotes") private var includeNotes = false

    var body: some View {
        Menu {
            Section("Opponents are shown by position only") {
                Button("Copy image of this step") { copyImage() }
                Button("Save image…") { saveImage() }
                Button("Copy as text") { copy { $0.text(inBB: amounts.inBB) } }
                Button("Copy as AI prompt") { copy { $0.aiPrompt() } }
                Button("Save .punted file…") {
                    save("\(detail.hand.gameType.label) hand.punted", .punted) { try SharedHand.encode([$0]) }
                }
                Button("Save web page (.html)…") {
                    save("\(detail.hand.gameType.label) hand.html", .html) { Data(try HTMLExport.page($0).utf8) }
                }
            }
            Toggle("Include my notes in files", isOn: $includeNotes)
        } label: {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        .fixedSize()
    }

    /// Every share goes through SharedHand, so nothing identifying can leak.
    private func shared() throws -> SharedHand {
        let note = try model.library?.detail(detail.row)?.notes
        return SharedHand(detail.hand, note: includeNotes ? note : nil)
    }

    private func copy(_ text: (Replay) -> String) {
        do {
            let safe = Replay(try SharedHand(detail.hand).hand())
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text(safe), forType: .string)
        } catch { model.message = error.localizedDescription }
    }

    private func image() -> NSImage? { Self.picture(of: detail.hand, step: step, amounts: amounts) }

    static func picture(of hand: Hand, step: Int, amounts: Amounts) -> NSImage? {
        guard let safe = try? Replay(SharedHand(hand).hand()) else { return nil }
        let renderer = ImageRenderer(content: PokerTableView(replay: safe, step: step, amounts: amounts)
            .frame(width: 900, height: 560).background(Theme.bg).environment(\.colorScheme, .dark))
        renderer.scale = 2
        return renderer.nsImage
    }

    private func copyImage() {
        guard let image = image() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }

    private func saveImage() {
        save("\(detail.hand.gameType.label) hand.png", .png) { _ in
            guard let tiff = image()?.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            return png
        }
    }

    private func save(_ name: String, _ type: UTType, _ data: (SharedHand) throws -> Data) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [type]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try data(try shared()).write(to: url) } catch { model.message = error.localizedDescription }
    }
}
