import PuntedCore
import PuntedStore
import SwiftUI
import UniformTypeIdentifiers

struct ShareMenu: View {
    /// Sharing is still in progress, so the button is shown but can't be used.
    static let isReady = false

    @Environment(AppModel.self) private var model
    /// The hand to share; nil disables the button.
    let id: Int?
    /// The replay step for images; nil means the end of the hand.
    var step: Int?
    var inBB = true
    @AppStorage("shareNotes") private var includeNotes = false

    var body: some View {
        Menu {
            Section("Opponents are shown by position only") {
                Button("Copy image of this hand") { with(copyImage) }
                Button("Save image…") { with(saveImage) }
                Button("Copy as text") { with { detail in copy(detail) { $0.text(inBB: inBB) } } }
                Button("Copy as AI prompt") { with { detail in copy(detail) { $0.aiPrompt() } } }
                Button("Save .punted file…") {
                    with { detail in save(detail, "\(detail.hand.gameType.label) hand.punted", .punted) { try SharedHand.encode([$0]) } }
                }
                Button("Save web page (.html)…") {
                    with { detail in save(detail, "\(detail.hand.gameType.label) hand.html", .html) { Data(try HTMLExport.page($0).utf8) } }
                }
            }
            Toggle("Include my notes in files", isOn: $includeNotes)
        } label: {
            Label("Share (in progress)", systemImage: "square.and.arrow.up").labelStyle(.titleAndIcon)
        }
        .fixedSize()
        .disabled(!Self.isReady || id == nil)
        .help(Self.isReady ? "Share this hand" : "Sharing is in progress")
    }

    private func with(_ work: (HandDetail) -> Void) {
        guard let id else { return }
        do { if let detail = try model.library?.detail(id) { work(detail) } } catch { model.message = error.localizedDescription }
    }

    /// Every share goes through SharedHand, so nothing identifying can leak.
    private func copy(_ detail: HandDetail, _ text: (Replay) -> String) {
        do {
            let safe = Replay(try SharedHand(detail.hand).hand())
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text(safe), forType: .string)
        } catch { model.message = error.localizedDescription }
    }

    private func image(_ detail: HandDetail) -> NSImage? {
        Self.picture(of: detail.hand, step: step ?? Replay(detail.hand).count - 1, amounts: Amounts(detail.hand, inBB: inBB))
    }

    static func picture(of hand: Hand, step: Int, amounts: Amounts) -> NSImage? {
        guard let safe = try? Replay(SharedHand(hand).hand()) else { return nil }
        let renderer = ImageRenderer(content: PokerTableView(replay: safe, step: step, amounts: amounts)
            .frame(width: 900, height: 560).background(Theme.bg).environment(\.colorScheme, .dark))
        renderer.scale = 2
        return renderer.nsImage
    }

    private func copyImage(_ detail: HandDetail) {
        guard let image = image(detail) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }

    private func saveImage(_ detail: HandDetail) {
        save(detail, "\(detail.hand.gameType.label) hand.png", .png) { _ in
            guard let tiff = image(detail)?.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            return png
        }
    }

    private func save(_ detail: HandDetail, _ name: String, _ type: UTType, _ data: (SharedHand) throws -> Data) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [type]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let shared = SharedHand(detail.hand, note: includeNotes ? detail.notes : nil)
            try data(shared).write(to: url)
        } catch { model.message = error.localizedDescription }
    }
}
