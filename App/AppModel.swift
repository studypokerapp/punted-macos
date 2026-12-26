import AppKit
import PuntedCore
import PuntedStore
import SwiftUI

@MainActor @Observable
final class AppModel {
    var filter = HandFilter() {
        didSet {
            guard filter != oldValue else { return }
            let fitted = filter.adapted()
            if fitted != filter { filter = fitted; return }
            if let game = filter.game, game != oldValue.game, remembers { UserDefaults.standard.set(game.rawValue, forKey: lastGameKey) }
            reload()
        }
    }
    /// The games you can switch between: Hold'em and PLO4 always, others once you have hands. One is always selected.
    var games: [Game] = [.holdem, .plo4]
    /// Games you switched on or off in Settings. The others follow the default.
    private var gameChoices: [String: Bool] = [:]

    private func listed(_ game: Game) -> Bool {
        gameChoices[game.rawValue] ?? (game == .holdem || game == .plo4 || counts[game] != nil)
    }
    func showsGame(_ game: Game) -> Bool { listed(game) }
    /// The last one can't be switched off.
    func canHide(_ game: Game) -> Bool { Game.allCases.contains { $0 != game && listed($0) } }

    func setShows(_ game: Game, _ on: Bool) {
        guard on || canHide(game) else { return }
        gameChoices[game.rawValue] = on
        if remembers { UserDefaults.standard.set(gameChoices, forKey: "gameChoices") }
        if !on && filter.game == game {
            let others = Game.allCases.filter(listed)
            if let next = others.first(where: hasHands) ?? others.first { switchGame(next) }
        }
        reload()
    }
    var seats: [String] = []
    var tagCounts: [(tag: String, games: [Game: Int])] = []
    var tagColors: [String: Int] = [:]
    var sheet: Sheet? { didSet { if sheet == nil { importing = []; relist() } } }
    /// Files waiting in the import window.
    var importing: [URL] = []
    var tagging: Set<HandRow.ID> = []
    /// A development run on a throwaway database doesn't change your settings.
    private let remembers = ProcessInfo.processInfo.environment["PUNTED_DB"] == nil

    enum Sheet: Identifiable, Equatable {
        case filters, statistics, tags, addHand, importing, profiles
        var id: String {
            switch self {
            case .filters: "filters"
            case .statistics: "statistics"
            case .tags: "tags"
            case .addHand: "addHand"
            case .importing: "importing"
            case .profiles: "profiles"
            }
        }
    }
    /// Hands ticked for a bulk action. Kept across pages, cleared by a new filter.
    var checked: Set<HandRow.ID> = []

    func check(_ id: Int) { if checked.remove(id) == nil { checked.insert(id) } }
    func checkPage(_ on: Bool) { if on { checked.formUnion(listed.map(\.id)) } else { checked.subtract(listed.map(\.id)) } }
    func checkAll() { checked = Set(rows.map(\.id)) }

    func favorite(_ ids: Set<Int>, _ on: Bool) {
        attempt { try $0.setStarred(ids, on) }
        if let id = open?.row, ids.contains(id) { open?.starred = on }
        reload()
    }

    func addTag(_ tag: String, to ids: Set<Int>) {
        attempt { try $0.addTag(ids, tag) }
        reload()
        if open != nil { refreshOpen() }
    }

    func delete(_ ids: Set<Int>) {
        attempt { try $0.delete(ids) }
        if let id = open?.row, ids.contains(id) { open = nil }
        checked.subtract(ids)
        selection.subtract(ids)
        reload()
    }
    /// Every hand matching the filter.
    private(set) var rows: [HandRow] = []
    /// The page of `rows` the table holds: drawing thousands of rows freezes the window.
    private(set) var listed: [HandRow] = []
    static let pageSizes = [25, 50, 100, 200]
    /// Hands on each page, remembered between launches.
    var pageSize = 100 {
        didSet {
            if remembers { UserDefaults.standard.set(pageSize, forKey: "pageSize") }
            turn(to: 0)
        }
    }
    private(set) var page = 0
    var pages: Int { max(1, (rows.count + pageSize - 1) / pageSize) }
    /// Goes up each time the table is given the results of a new query.
    private(set) var results = 0
    private var stale = false
    /// The filter the table is showing.
    private var shown: HandFilter?
    private(set) var isLoading = false
    private var loading: Task<Void, Never>?

    /// Hands the latest results to the table. While a sheet covers it, this waits, so the sheet stays quick.
    private func relist() {
        guard stale, sheet == nil else { return }
        stale = false
        // The same filter again (a new tag, an import): stay on your page.
        if filter == shown {
            if !checked.isEmpty { checked.formIntersection(rows.map(\.id)) }
            cut(page)
            return
        }
        shown = filter
        checked = []
        cut(0)
        results += 1
    }

    private func cut(_ wanted: Int) {
        page = min(max(wanted, 0), pages - 1)
        listed = Array(rows.dropFirst(page * pageSize).prefix(pageSize))
    }

    func turn(to wanted: Int) {
        cut(wanted)
        results += 1
    }

    /// Turns to the page holding a row, so it can be scrolled to.
    func reveal(_ id: Int) {
        if !listed.contains(where: { $0.id == id }), let at = rows.firstIndex(where: { $0.id == id }) { cut(at / pageSize) }
    }

    private func patch(_ id: Int, _ change: (inout HandRow) -> Void) {
        if let at = rows.firstIndex(where: { $0.id == id }) { change(&rows[at]) }
        if let at = listed.firstIndex(where: { $0.id == id }) { change(&listed[at]) }
    }

    /// Runs away from the main thread. Gives nothing if a newer filter has replaced this one.
    private nonisolated static func fetch(_ library: Library, _ filter: HandFilter) async throws -> [HandRow]? {
        if Task.isCancelled { return nil }
        let rows = try library.hands(filter)
        return Task.isCancelled ? nil : rows
    }

    private func query() {
        guard let library else { return }
        loading?.cancel()
        isLoading = true
        let filter = filter
        loading = Task {
            do {
                guard let found = try await Self.fetch(library, filter), !Task.isCancelled else { return }
                rows = found
                stale = true
                relist()
            } catch {
                if Task.isCancelled { return }
                message = error.localizedDescription
            }
            isLoading = false
        }
    }

    /// Waits until the latest filter has been applied.
    func settled() async { await loading?.value }
    var total = 0
    private(set) var counts: [Game: Int] = [:]
    func hasHands(_ game: Game) -> Bool { counts[game] != nil }

    func switchGame(_ game: Game) {
        selection = []
        filter.game = game
    }
    var tags: [String] = []
    var views: [SavedView] = []
    /// The hand in the replay window, if it is open.
    var open: HandDetail?
    /// Goes up each time a replay is asked for, so the window is opened or brought forward.
    private(set) var replayRequest = 0

    func replay(_ id: Int) {
        show(id)
        replayRequest += 1
    }
    var selection: Set<HandRow.ID> = []
    var progress: Double?
    var message: String?
    var report: ImportReport?
    /// A hand from a .punted file, shown before you decide to keep it.
    var incoming: [SharedHand]?

    private(set) var library: Library?
    private(set) var profiles: Profiles
    /// Each profile remembers its own last game.
    private var lastGameKey: String { profiles.current.isMain ? "lastGame" : "lastGame.\(profiles.currentID)" }

    init() {
        let saved = UserDefaults.standard.integer(forKey: "pageSize")
        if remembers && Self.pageSizes.contains(saved) { pageSize = saved }
        if remembers { gameChoices = UserDefaults.standard.dictionary(forKey: "gameChoices") as? [String: Bool] ?? [:] }
        do {
            // PUNTED_DB points a development build at a throwaway database.
            let main = try ProcessInfo.processInfo.environment["PUNTED_DB"].map { URL(fileURLWithPath: $0) } ?? Library.defaultURL()
            profiles = Profiles(mainDatabase: main)
            library = try Library(path: profiles.database(profiles.currentID).path)
        } catch {
            profiles = Profiles(mainDatabase: URL(fileURLWithPath: "/dev/null"))
            library = nil
            message = error.localizedDescription
        }
        reload()
    }

    /// Opens another profile's database and starts from a clean view of it.
    func switchProfile(_ id: String) {
        guard id != profiles.currentID, progress == nil else { return }
        do {
            // Open it first, so a database that won't open leaves you where you were.
            let next = try Library(path: profiles.database(id).path)
            try profiles.choose(id)
            loading?.cancel()
            library = next
            open = nil
            selection = []; checked = []; tagging = []
            report = nil; incoming = nil
            rows = []; listed = []; page = 0; shown = nil; stale = false
            total = 0; counts = [:]; tags = []; tagCounts = []; tagColors = [:]; views = []; seats = []
            filter = HandFilter()
            results += 1
            reload()
        } catch { message = error.localizedDescription }
    }

    /// Creates a profile and switches to it. False if the name can't be used.
    func addProfile(_ name: String) -> Bool {
        guard progress == nil else { return false }
        do { switchProfile(try profiles.add(name).id); return true }
        catch { message = error.localizedDescription; return false }
    }

    func renameProfile(_ id: String, to name: String) {
        do { try profiles.rename(id, to: name) } catch { message = error.localizedDescription }
    }

    func deleteProfile(_ id: String) {
        do {
            try profiles.delete(id)
            UserDefaults.standard.removeObject(forKey: "lastGame.\(id)")
        } catch { message = error.localizedDescription }
    }

    /// The game you last looked at, else the one you played most recently.
    private func pickGame() {
        guard filter.game == nil, total > 0 else { return }
        let last = remembers ? UserDefaults.standard.string(forKey: lastGameKey).flatMap(Game.init(rawValue:)) : nil
        attempt { library in
            let latest = try library.latestGame()
            let shown = Game.allCases.filter(listed)
            filter.game = [last, latest].compactMap { $0 }.first(where: shown.contains) ?? shown.first(where: hasHands) ?? shown.first
        }
    }

    /// A filter for a sidebar entry or saved view, kept to one game.
    func scoped(_ change: (inout HandFilter) -> Void) -> HandFilter {
        var f = HandFilter()
        f.game = filter.game
        change(&f)
        return f
    }

    func addTag(_ tag: String) {
        let ids = tagging
        tagging = []
        addTag(tag, to: ids)
    }

    /// Lists the hands carrying a tag, switching game if this one has none.
    func showTag(_ tag: String) {
        let has = tagCounts.first { $0.tag == tag }?.games ?? [:]
        let game = filter.game.flatMap { has[$0] == nil ? nil : $0 } ?? has.max { $0.value < $1.value }?.key
        var next = scoped { $0.tags = [tag] }
        next.game = game ?? filter.game
        filter = next
        sheet = nil
    }

    func createTag(_ tag: String, color: Int? = nil) {
        attempt { library in
            try library.createTag(tag, color: color)
            try loadTags(library)
        }
    }

    func setTagColor(_ tag: String, _ color: Int) {
        attempt { library in
            try library.setTagColor(tag, color)
            tagColors = try library.tagColors()
        }
    }

    /// The colour a new tag would get.
    var nextTagColor: Int { tagCounts.count % Library.tagColorCount }

    private func loadTags(_ library: Library) throws {
        tags = try library.allTags(game: filter.game)
        tagCounts = try library.tagCounts()
        tagColors = try library.tagColors()
    }

    func changeTags(_ work: (Library) throws -> Void) {
        attempt(work)
        filter.tags = filter.tags.intersection((try? library?.allTags()) ?? [])
        reload()
        if open != nil { refreshOpen() }
    }

    func attempt(_ work: (Library) throws -> Void) {
        guard let library else { return }
        do { try work(library) } catch { message = error.localizedDescription }
    }

    func reload() {
        attempt { library in
            counts = try library.gameCounts()
            total = try library.count()
            views = try library.savedViews()
        }
        pickGame()
        // The game on screen is always in the list, even one you switched off and then opened through a tag.
        games = Game.allCases.filter { listed($0) || $0 == filter.game }
        attempt { library in
            try loadTags(library)
            seats = try library.seats(filter.game)
        }
        query()
    }

    /// Opens the import window; files are picked or dropped there.
    func showImport() {
        if progress == nil { sheet = .importing }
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
        if rest.isEmpty {
            // Let the "Add shared hand?" question show.
            if incoming != nil && sheet == .importing { sheet = nil }
        } else if progress == nil {
            importing += rest.filter { !importing.contains($0) }
            sheet = .importing
        }
    }

    func startImport(_ urls: [URL], tags: [String] = []) {
        guard let library, progress == nil else { return }
        progress = 0
        report = nil
        let access = urls.filter { $0.startAccessingSecurityScopedResource() }
        Task {
            let report = await Task.detached {
                library.importFiles(urls, tags: tags) { done in Task { @MainActor in if self.progress != nil { self.progress = done } } }
            }.value
            access.forEach { $0.stopAccessingSecurityScopedResource() }
            progress = nil
            self.report = report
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
            if let game = try hands.first?.hand().gameType { filter.game = game }
            if hands.count == 1, let first { replay(first) }
        }
    }

    func show(_ id: Int) {
        attempt { open = try $0.detail(id); selection = [id] }
    }

    /// Moves to the next or previous hand in the current list.
    func step(_ delta: Int) {
        guard let id = open?.row, let at = rows.firstIndex(where: { $0.id == id }), rows.indices.contains(at + delta) else { return }
        show(rows[at + delta].id)
    }

    /// Marks change the row in place: rebuilding the table would lose your place in it.
    func setStar(_ id: Int, _ on: Bool) {
        attempt { try $0.setStarred(id, on) }
        if open?.row == id { open?.starred = on }
        if filter.starredOnly { reload() }
        else { patch(id) { $0.starred = on } }
    }

    func setTag(_ id: Int, _ tag: String, _ on: Bool) {
        attempt { try on ? $0.addTag(id, tag) : $0.removeTag(id, tag) }
        attempt { library in
            try loadTags(library)
            if let detail = try library.detail(id) {
                if open?.row == id { open = detail }
                patch(id) { $0.tags = detail.tags }
            }
        }
        if !filter.tags.isEmpty { reload() }
    }

    func setNotes(_ id: Int, _ notes: String) {
        attempt { try $0.setNotes(id, notes) }
        if open?.row == id { open?.notes = notes }
        patch(id) { $0.notes = notes }
    }

    /// Puts the hand on the clipboard as a question for an AI, without anything that names an opponent.
    func copyForAI(_ id: Int) -> Bool {
        var done = false
        attempt { library in
            guard let detail = try library.detail(id) else { return }
            let prompt = Replay(try SharedHand(detail.hand).hand()).aiPrompt()
            NSPasteboard.general.clearContents()
            done = NSPasteboard.general.setString(prompt, forType: .string)
        }
        return done
    }

    func addHand(_ hand: Hand) {
        attempt { library in
            let id = try library.addManual(hand)
            sheet = nil
            var next = HandFilter()
            next.game = hand.gameType
            next.sort = filter.sort; next.ascending = filter.ascending
            filter = next
            reload()
            replay(id)
        }
    }

    func refreshOpen() {
        guard let id = open?.row else { return }
        attempt { open = try $0.detail(id) }
        attempt { library in
            try loadTags(library)
        }
        if !filter.tags.isEmpty { reload() }
        else { let tags = open?.tags ?? []; patch(id) { $0.tags = tags } }
    }
}
