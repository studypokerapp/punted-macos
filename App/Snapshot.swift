#if DEBUG
import AppKit

/// Development only: PUNTED_SNAPSHOT=/path.png saves the window and quits.
/// Needs no screen recording permission.
@MainActor
enum Snapshot {
    static func run(_ model: AppModel) async {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["PUNTED_SNAPSHOT"] else { return }
        if let files = env["PUNTED_IMPORT"] { model.open(files.split(separator: ":").map { URL(fileURLWithPath: String($0)) }) }
        repeat { try? await Task.sleep(for: .seconds(1)) } while model.progress != nil
        model.message = nil
        if let game = env["PUNTED_GAME"] { model.filter.game = .init(rawValue: game) }
        if let cards = env["PUNTED_CARDS"] { model.filter.heroCards = cards }
        if let pick = env["PUNTED_OPEN"], let n = Int(pick) {
            var f = model.filter; f.sort = .pot; model.filter = f
            if model.rows.indices.contains(n) { model.show(model.rows[n].id) }
        }
        try? await Task.sleep(for: .seconds(2))
        if let out = env["PUNTED_SHARE"], let detail = model.open,
           let image = ShareMenu.picture(of: detail.hand, step: env["PUNTED_STEP"].flatMap(Int.init) ?? 0, amounts: .init(detail.hand, inBB: true)),
           let tiff = image.tiffRepresentation {
            try? NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
        }
        if env["PUNTED_HOLD"] != nil, let window = NSApp.windows.first(where: \.isVisible) {
            try? "\(window.windowNumber)".write(toFile: path, atomically: true, encoding: .utf8)
            try? await Task.sleep(for: .seconds(20))
            exit(0)
        }
        guard let view = NSApp.windows.first(where: \.isVisible)?.contentView?.superview,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        exit(0)
    }
}
#endif
