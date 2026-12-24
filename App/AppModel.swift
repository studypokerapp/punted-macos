import AppKit
import PuntedCore
import PuntedStore
import SwiftUI

@MainActor @Observable
final class AppModel {
    var filter = HandFilter() { didSet { if filter != oldValue { generation += 1; reload() } } }
    /// Changes with the filter, so the table is rebuilt: diffing thousands of reordered rows hangs SwiftUI.
    private(set) var generation = 0
    var rows: [HandRow] = []
    var total = 0
    var tags: [String] = []
    var views: [SavedView] = []
    var open: HandDetail?
    var selection: HandRow.ID?
    var progress: Double?
    var message: String?
    /// A hand from a .punted file, shown before you decide to keep it.
    var incoming: [SharedHand]?

    let library: Library?

    init() {
        do {
            // PUNTED_DB points a development build at a throwaway database.
            let path = try ProcessInfo.processInfo.environment["PUNTED_DB"] ?? Library.defaultURL().path
            library = try Library(path: path)
        } catch {
            library = nil
            message = error.localizedDescription
        }
        reload()
    }

    func attempt(_ work: (Library) throws -> Void) {
        guard let library else { return }
        do { try work(library) } catch { message = error.localizedDescription }
    }

    func reload() {
        attempt { library in
            rows = try library.hands(filter)
            total = try library.count()
            tags = try library.allTags()
            views = try library.savedViews()
        }
    }

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.message = "Choose GGPoker hand histories (.txt, .zip or a folder), or a shared .punted file."
        if panel.runModal() == .OK { open(panel.urls) }
    }

    func open(_ urls: [URL]) {
        let shared = urls.filter { $0.pathExtension.lowercased() == "punted" }
        for url in shared {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 5 << 20 else { throw SharedHand.Invalid(reason: "the file is too large") }
                let hands = try SharedHand.decode(Data(contentsOf: url))
                _ = try hands.map { try $0.hand() } // reject bad files before showing anything
                incoming = hands
            } catch { message = error.localizedDescription }
        }
        let rest = urls.filter { !shared.contains($0) }
        guard !rest.isEmpty, let library, progress == nil else { return }
        progress = 0
        let access = rest.filter { $0.startAccessingSecurityScopedResource() }
        Task {
            let report = await Task.detached {
                library.importFiles(rest) { done in Task { @MainActor in if self.progress != nil { self.progress = done } } }
            }.value
            access.forEach { $0.stopAccessingSecurityScopedResource() }
            progress = nil
            var text = "Added \(report.added.formatted()) hands"
            if report.duplicates > 0 { text += ", skipped \(report.duplicates.formatted()) already in your library" }
            if !report.unrecognized.isEmpty { text += ". \(report.unrecognized.count) hands couldn't be read, e.g. \(report.unrecognized[0].prefix(90))" }
            if !report.failures.isEmpty { text += ". " + report.failures.joined(separator: "; ") }
            message = text + "."
            reload()
        }
    }

    func keepIncoming() {
        guard let hands = incoming else { return }
        attempt { library in
            var first: Int?
            for hand in hands { let id = try library.addShared(hand); first = first ?? id }
            incoming = nil
            reload()
            if hands.count == 1, let first { show(first) }
        }
    }

    func show(_ id: Int) {
        attempt { open = try $0.detail(id); selection = id }
    }

    /// Moves to the next or previous hand in the current list.
    func step(_ delta: Int) {
        guard let id = open?.row, let at = rows.firstIndex(where: { $0.id == id }), rows.indices.contains(at + delta) else { return }
        show(rows[at + delta].id)
    }

    func setStar(_ id: Int, _ on: Bool) {
        attempt { try $0.setStarred(id, on) }
        if open?.row == id { open?.starred = on }
        reload()
    }

    func refreshOpen() {
        guard let id = open?.row else { return }
        attempt { open = try $0.detail(id) }
        reload()
    }
}
