#if DEBUG
import AppKit
import PuntedStore
import SwiftUI

/// Development only: PUNTED_SNAPSHOT=/path.png saves the window and quits.
/// Needs no screen recording permission.
@MainActor
enum Snapshot {
    /// Runs on a throwaway database keep their settings apart from yours.
    static var defaults: UserDefaults {
        let env = ProcessInfo.processInfo.environment
        guard env["PUNTED_DB"] != nil, let suite = UserDefaults(suiteName: "app.punted.mac.dev") else { return .standard }
        return suite
    }

    static func run(_ model: AppModel) async {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["PUNTED_SNAPSHOT"] else { return }
        if env["PUNTED_STAGES"] != nil {
            // The empty library, the import under way, and its result.
            try? await Task.sleep(for: .seconds(2))
            guard let window = NSApp.windows.first(where: \.isVisible) else { exit(1) }
            try? "\(window.windowNumber)".write(toFile: path, atomically: true, encoding: .utf8)
            try? await Task.sleep(for: .seconds(3))
            if let files = env["PUNTED_IMPORT"] { model.startImport([URL(fileURLWithPath: files)]) }
            // Staged states that a real import passes through too quickly to photograph.
            if let stage = env["PUNTED_STAGE"] {
                try? await Task.sleep(for: .seconds(6))
                model.report = nil
                if stage == "progress" { model.progress = 0.45 }
                else {
                    var report = PuntedStore.ImportReport()
                    report.added = 1234; report.duplicates = 56
                    report.unrecognized = ["Poker Hand #SD1: ShortDeck ($1/$2) - 2026/12/01 10:00:00"]
                    model.report = report
                }
            }
            try? await Task.sleep(for: .seconds(30))
            exit(0)
        }
        if let files = env["PUNTED_IMPORT"] { model.startImport(files.split(separator: ":").map { URL(fileURLWithPath: String($0)) }) }
        repeat { try? await Task.sleep(for: .seconds(1)) } while model.progress != nil
        model.message = nil
        defaults.set(env["PUNTED_STATS"] != nil, forKey: "showStats")
        if let name = env["PUNTED_PROFILE"] { _ = model.addProfile(name) }
        if let id = env["PUNTED_SWITCH"] { await model.settled(); model.switchProfile(id); await model.settled() }
        if let game = env["PUNTED_GAME"] { model.filter.game = .init(rawValue: game) }
        if let action = env["PUNTED_RIVER"] { model.filter.riverActions = [action] }
        if let action = env["PUNTED_FLOP"] { model.filter.flopActions = [action]; model.filter.inPosition = true }
        if env["PUNTED_SHOWDOWN"] != nil { model.filter.showdown = true; model.filter.preflopActions = ["call", "raise", "3bet"] }
        if env["PUNTED_PREFLOP"] != nil { model.filter.sawFlop = false }
        if env["PUNTED_POSTFLOP"] != nil { model.filter.sawFlop = true; model.filter.flopActions = ["check_raise"] }
        if let cards = env["PUNTED_CARDS"] { model.filter.heroCards = cards }
        if let pick = env["PUNTED_OPEN"], let n = Int(pick) {
            var f = model.filter; f.sort = .pot; model.filter = f
            await model.settled()
            if model.rows.indices.contains(n) { model.replay(model.rows[n].id) }
        }
        await model.settled()
        if env["PUNTED_SELECT"] != nil, let first = model.rows.first { model.selection = [first.id] }
        // "+id" shows a column, "-id" hides it, as the Columns menu does.
        if let wanted = env["PUNTED_COLUMNS"] {
            var columns = TableColumnCustomization<HandRow>()
            for item in wanted.split(separator: ",") { columns[visibility: String(item.dropFirst())] = item.first == "+" ? .visible : .hidden }
            defaults.set(try? JSONEncoder().encode(columns), forKey: "handColumns")
        }
        if let sheet = env["PUNTED_SHEET"] {
            let all: [AppModel.Sheet] = [.filters, .statistics, .tags, .addHand, .importing, .profiles]
            model.sheet = all.first { $0.id == sheet }
        }
        if let files = env["PUNTED_CHOOSE"] { model.open([URL(fileURLWithPath: files)]) }
        if let n = env["PUNTED_CHECK"].flatMap(Int.init) { await model.settled(); model.checked = Set(model.listed.prefix(n).map(\.id)) }
        if let page = env["PUNTED_PAGE"].flatMap(Int.init) { model.turn(to: page) }
        try? await Task.sleep(for: .seconds(2))
        if let out = env["PUNTED_SHARE"], let detail = model.open,
           let image = ShareMenu.picture(of: detail.hand, step: env["PUNTED_STEP"].flatMap(Int.init) ?? 0, amounts: .init(detail.hand, inBB: true)),
           let tiff = image.tiffRepresentation {
            try? NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
        }
        if env["PUNTED_HOLD"] != nil, let window = NSApp.windows.first(where: \.isVisible) {
            let replay = model.open == nil ? nil : NSApp.windows.first { $0.isVisible && $0.title == "Replay" }
            let settings = env["PUNTED_SETTINGS"] == nil ? nil : NSApp.windows.first { $0.isVisible && $0 !== window && $0.title.contains("Settings") }
            try? "\((settings ?? replay ?? window.attachedSheet ?? window).windowNumber)".write(toFile: path, atomically: true, encoding: .utf8)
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
