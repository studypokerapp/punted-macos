import Foundation
import PuntedCore

public struct HandRow: Identifiable, Sendable, Equatable {
    public let id: Int
    public let playedAt: String
    public let game: Game
    public let label: String
    public let position: String
    public let heroCards: [String]
    public let board: [String]
    public let potBB: Double
    public let netBB: Double
    public var starred: Bool
    public let shared: Bool
    public let stackBB: Double
    public let potType: String
    public let line: String
    /// Everyone's actions after the flop, for `StreetLine.decode`.
    public let streets: String
    public var tags: [String]
    public var notes: String
    /// "heads_up" or "multiway"; empty when there was no flop.
    public var players: String
}

public struct HandDetail: Sendable {
    public let row: Int
    public let hand: Hand
    public var notes: String
    public var starred: Bool
    public var tags: [String]
    /// Set for hands opened from a .punted file; they carry no opponent data.
    public let shared: Bool
}

public struct ImportReport: Sendable, Equatable {
    public var added = 0
    public var duplicates = 0
    public var files = 0
    /// Hands given any of the tags asked for, new and already stored.
    public var tagged = 0
    public var tags: [String] = []
    public var unrecognized: [String] = []
    public var failures: [String] = []
    public init() {}
}

public struct SavedView: Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let filter: HandFilter
}

/// The local hand database. Every call is serialised, so it is safe from any thread.
public final class Library: @unchecked Sendable {
    private let db: SQLite
    private let lock = NSLock()

    public init(path: String) throws {
        db = try SQLite(path: path)
        try migrate()
        try reanalyze()
    }

    public static func defaultURL() throws -> URL {
        let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Punted", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("hands.sqlite")
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }
        return try body()
    }

    private func migrate() throws {
        try db.exec("""
        CREATE TABLE IF NOT EXISTS hand (
          id INTEGER PRIMARY KEY, hand_id TEXT NOT NULL UNIQUE, source TEXT NOT NULL, source_file TEXT,
          imported_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, analyzer_version INTEGER NOT NULL,
          game TEXT NOT NULL, format TEXT NOT NULL, label TEXT NOT NULL, played_at TEXT NOT NULL,
          position TEXT NOT NULL, hero_cards TEXT NOT NULL, rank_key TEXT, suitedness TEXT, board TEXT NOT NULL,
          stack_bb REAL, pot_bb REAL NOT NULL, hero_net_bb REAL NOT NULL, hero_won INTEGER NOT NULL,
          showdown INTEGER NOT NULL, pot_type TEXT NOT NULL, flop_type TEXT, flop_texture TEXT, flop_high TEXT,
          starred INTEGER NOT NULL DEFAULT 0, notes TEXT NOT NULL DEFAULT '');
        CREATE INDEX IF NOT EXISTS hand_date ON hand(played_at);
        CREATE INDEX IF NOT EXISTS hand_game_date ON hand(game, played_at);
        DROP INDEX IF EXISTS hand_pot;
        CREATE INDEX IF NOT EXISTS hand_game_pot ON hand(game, pot_bb);
        CREATE INDEX IF NOT EXISTS hand_game_position ON hand(game, position);
        CREATE INDEX IF NOT EXISTS hand_game_result ON hand(game, hero_net_bb);
        CREATE TABLE IF NOT EXISTS hand_text (hand INTEGER PRIMARY KEY REFERENCES hand(id) ON DELETE CASCADE, raw TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS hand_label (kind TEXT NOT NULL, value TEXT NOT NULL,
          hand INTEGER NOT NULL REFERENCES hand(id) ON DELETE CASCADE, PRIMARY KEY (kind, value, hand)) WITHOUT ROWID;
        CREATE INDEX IF NOT EXISTS label_hand ON hand_label(hand);
        CREATE TABLE IF NOT EXISTS hand_tag (hand INTEGER NOT NULL REFERENCES hand(id) ON DELETE CASCADE, tag TEXT NOT NULL,
          PRIMARY KEY (hand, tag)) WITHOUT ROWID;
        CREATE TABLE IF NOT EXISTS tag (name TEXT PRIMARY KEY) WITHOUT ROWID;
        INSERT OR IGNORE INTO tag (name) SELECT DISTINCT tag FROM hand_tag;
        -- A tag stays in your list even when no hand has it.
        CREATE TRIGGER IF NOT EXISTS tag_kept AFTER INSERT ON hand_tag BEGIN INSERT OR IGNORE INTO tag (name) VALUES (new.tag); END;
        CREATE TABLE IF NOT EXISTS saved_view (id INTEGER PRIMARY KEY, name TEXT NOT NULL, filter TEXT NOT NULL);
        """)
        let existing = Set(try db.run("PRAGMA table_info(hand)").compactMap { $0.string("name") })
        for column in ["saw_flop", "vpip", "pfr", "three_bet", "three_bet_chance", "cbet", "cbet_chance",
                       "went_sd", "won_sd", "aggressive", "calls"] where !existing.contains(column) {
            try db.exec("ALTER TABLE hand ADD COLUMN \(column) INTEGER NOT NULL DEFAULT 0")
        }
        // NULL when there was no flop to have a position on.
        if !existing.contains("in_position") { try db.exec("ALTER TABLE hand ADD COLUMN in_position INTEGER") }
        if !existing.contains("line") { try db.exec("ALTER TABLE hand ADD COLUMN line TEXT NOT NULL DEFAULT ''") }
        if !existing.contains("streets") { try db.exec("ALTER TABLE hand ADD COLUMN streets TEXT NOT NULL DEFAULT ''") }
        // Added after tags, so older libraries get the column and a colour for each tag they have.
        if !(try db.run("PRAGMA table_info(tag)").contains { $0.string("name") == "color" }) {
            try db.exec("ALTER TABLE tag ADD COLUMN color INTEGER")
        }
        try db.exec("""
        UPDATE tag SET color = (SELECT COUNT(*) FROM tag AS t WHERE t.name < tag.name) % \(Self.tagColorCount) WHERE color IS NULL;
        CREATE TRIGGER IF NOT EXISTS tag_colored AFTER INSERT ON tag WHEN new.color IS NULL BEGIN
          UPDATE tag SET color = ((SELECT COUNT(*) FROM tag) - 1) % \(Self.tagColorCount) WHERE name = new.name; END;
        """)
        // Lets SQLite learn which index narrows most.
        try db.exec("PRAGMA analysis_limit=1000; PRAGMA optimize=0x10002;")
    }

    /// Fills in data added by newer versions from each hand's stored text. Stars, notes and tags are untouched.
    private func reanalyze() throws {
        try locked {
            let old = try db.run("SELECT id FROM hand WHERE analyzer_version < ?", [Analyzer.version]).compactMap { $0.int("id") }
            guard !old.isEmpty else { return }
            try db.transaction {
                for id in old {
                    guard let r = try db.run("SELECT source, raw FROM hand JOIN hand_text ON hand_text.hand = hand.id WHERE id = ?", [id]).first,
                          let raw = r.string("raw") else { continue }
                    let hand = try? Self.read(raw, source: r.string("source"))
                    guard let hand else { continue }
                    try derive(id, hand, Analyzer.analyze(hand))
                }
            }
        }
    }

    /// Stores what is worked out from a hand's actions. Caller holds the lock.
    private func derive(_ id: Int, _ hand: Hand, _ a: Analysis) throws {
        let h = HeroLine(hand, a)
        try db.run("""
        UPDATE hand SET analyzer_version = ?, saw_flop = ?, vpip = ?, pfr = ?, three_bet = ?, three_bet_chance = ?, cbet = ?,
          cbet_chance = ?, went_sd = ?, won_sd = ?, aggressive = ?, calls = ?, line = ?, in_position = ?, streets = ? WHERE id = ?
        """, [Analyzer.version, h.sawFlop, h.vpip, h.pfr, h.threeBet, h.threeBetChance, h.cbet, h.cbetChance,
              h.wentToShowdown, h.wonShowdown, h.aggressive, h.calls, h.text, h.inPosition,
              StreetLine.encode(StreetLine.moves(hand)), id])
        try db.run("DELETE FROM hand_label WHERE hand = ?", [id])
        for (kind, values) in [("shape", a.heroHandShapes), ("flop", a.heroFlopTags), ("turn", a.heroTurnTags), ("river", a.heroRiverTags),
                               ("act_pre", Array(h.preflop)), ("act_flop", Array(h.flop)), ("act_turn", Array(h.turn)),
                               ("act_river", Array(h.river)), ("extra", Array(Extra.of(hand)))] {
            for value in values { try db.run("INSERT OR IGNORE INTO hand_label (kind, value, hand) VALUES (?,?,?)", [kind, value, id]) }
        }
    }

    /// The stored text is a GGPoker hand, a shared file or a hand typed in here.
    private static func read(_ raw: String, source: String?) throws -> Hand? {
        switch source {
        case "shared": try SharedHand.decode(Data(raw.utf8)).first?.hand()
        case "manual": try JSONDecoder().decode(Hand.self, from: Data(raw.utf8))
        default: Parser.parseHand(raw)
        }
    }

    /// Saves a hand you typed in. Returns its row id.
    public func addManual(_ hand: Hand) throws -> Int {
        let raw = String(decoding: try JSONEncoder().encode(hand), as: UTF8.self)
        return try locked {
            try db.transaction { _ = try insert(hand, Analyzer.analyze(hand), raw: raw, source: "manual", file: nil) }
            return try db.run("SELECT id FROM hand WHERE hand_id = ?", [hand.handId])[0].int("id")!
        }
    }

    // MARK: - Import

    private struct Prepared: Sendable {
        let hand: Hand
        let analysis: Analysis
        let raw: String
    }

    public func importFiles(_ urls: [URL], tags: [String] = [], progress: (@Sendable (Double) -> Void)? = nil) -> ImportReport {
        var report = ImportReport()
        for tag in tags.map(Self.tagName) where !tag.isEmpty && !report.tags.contains(tag) { report.tags.append(tag) }
        let names = report.tags
        var texts: [TextFile] = []
        for url in urls {
            do { texts += try HandFiles.read(url) }
            catch { report.failures.append("\(url.lastPathComponent): \(error.localizedDescription)") }
        }
        report.files = texts.count

        // Parse and analyse across cores, a few files at a time; write one batch per transaction.
        let width = max(2, ProcessInfo.processInfo.activeProcessorCount)
        var start = 0
        while start < texts.count {
            let batch = Array(texts[start..<min(start + width, texts.count)])
            let results = Results(count: batch.count)
            DispatchQueue.concurrentPerform(iterations: batch.count) { i in
                let parsed = Parser.parse(batch[i].text)
                let fresh = parsed.hands.filter { !self.contains($0.hand.handId) }
                results.set(i, (fresh.map { Prepared(hand: $0.hand, analysis: Analyzer.analyze($0.hand), raw: $0.raw) },
                                parsed.hands.map(\.hand.handId), parsed.unrecognized))
            }
            for (i, result) in results.all.enumerated() {
                guard let (hands, ids, unrecognized) = result else { continue }
                report.duplicates += ids.count - hands.count
                report.unrecognized += unrecognized
                do {
                    var added = 0, tagged = 0
                    try locked {
                        try db.transaction {
                            for p in hands {
                                if try insert(p.hand, p.analysis, raw: p.raw, source: "import", file: batch[i].name) { added += 1 }
                                else { report.duplicates += 1 }
                            }
                            if !names.isEmpty {
                                for handId in ids {
                                    var changed = false
                                    for name in names {
                                        try db.run("INSERT OR IGNORE INTO hand_tag (hand, tag) SELECT id, ? FROM hand WHERE hand_id = ?", [name, handId])
                                        if db.changes > 0 { changed = true }
                                    }
                                    if changed { tagged += 1 }
                                }
                            }
                        }
                    }
                    report.added += added
                    report.tagged += tagged
                } catch {
                    report.failures.append("\(batch[i].name): \(error.localizedDescription)")
                }
            }
            start += width
            progress?(Double(min(start, texts.count)) / Double(texts.count))
        }
        return report
    }

    /// How many hands the files hold, to show before importing them.
    public static func countHands(_ urls: [URL]) -> Int {
        urls.reduce(0) { total, url in
            total + ((try? HandFiles.read(url)) ?? []).reduce(0) { $0 + Parser.split($1.text).count }
        }
    }

    private final class Results: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var all: [([Prepared], [String], [String])?]
        init(count: Int) { all = Array(repeating: nil, count: count) }
        func set(_ i: Int, _ value: ([Prepared], [String], [String])) { lock.lock(); all[i] = value; lock.unlock() }
    }

    private func contains(_ handId: String) -> Bool {
        locked { (try? db.run("SELECT 1 FROM hand WHERE hand_id = ?", [handId]).isEmpty == false) ?? false }
    }

    /// Caller holds the lock. Returns false when the hand is already stored.
    private func insert(_ hand: Hand, _ a: Analysis, raw: String, source: String, file: String?) throws -> Bool {
        let bb = hand.bb == 0 ? 1 : hand.bb
        try db.run("""
        INSERT OR IGNORE INTO hand (hand_id, source, source_file, analyzer_version, game, format, label, played_at, position,
          hero_cards, rank_key, suitedness, board, stack_bb, pot_bb, hero_net_bb, hero_won, showdown, pot_type, flop_type,
          flop_texture, flop_high) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
        """, [hand.handId, source, file, Analyzer.version, hand.gameType.rawValue, hand.format, hand.gameLabel, hand.dateTime,
              hand.positions[hand.heroName] ?? "", (hand.heroCards ?? []).joined(separator: " "), a.heroCardRankKey,
              a.heroSuitedness, hand.board.joined(separator: " "), a.stackDepthBB, a.potSizeBB, round1(hand.heroNet / bb),
              a.heroWon, a.wentToShowdown, a.potType, a.flopType, a.flopTexture, a.flopHighCard])
        guard db.changes == 1 else { return false }
        let id = try db.run("SELECT last_insert_rowid() AS id")[0].int("id")!
        try db.run("INSERT INTO hand_text (hand, raw) VALUES (?, ?)", [id, raw])
        try derive(id, hand, a)
        return true
    }

    /// Saves a hand received from someone else. Returns its row id.
    public func addShared(_ shared: SharedHand) throws -> Int {
        let hand = try shared.hand()
        let data = try SharedHand.encode([shared])
        return try locked {
            try db.transaction {
                if try insert(hand, Analyzer.analyze(hand), raw: String(decoding: data, as: UTF8.self), source: "shared", file: nil),
                   let note = shared.note {
                    try db.run("UPDATE hand SET notes = ? WHERE hand_id = ?", [note, hand.handId])
                }
            }
            return try db.run("SELECT id FROM hand WHERE hand_id = ?", [hand.handId])[0].int("id")!
        }
    }

    // MARK: - Reading

    public func count(_ filter: HandFilter = HandFilter()) throws -> Int {
        let (clause, values) = filter.sql()
        return try locked { try db.run("SELECT COUNT(*) AS n FROM hand \(clause)", values)[0].int("n") ?? 0 }
    }

    public func hands(_ filter: HandFilter, limit: Int = 100_000) throws -> [HandRow] {
        let (clause, values) = filter.sql()
        let order = "\(filter.sort.rawValue) \(filter.ascending ? "ASC" : "DESC"), id DESC"
        let rows = try locked {
            try db.run("SELECT id, played_at, game, label, position, hero_cards, board, pot_bb, hero_net_bb, starred, source, stack_bb, pot_type, line, streets, notes, flop_type, (SELECT group_concat(tag, char(10)) FROM hand_tag WHERE hand_tag.hand = hand.id) AS tag_list FROM hand \(clause) ORDER BY \(order) LIMIT ?",
                       values + [limit])
        }
        return rows.map { r in
            HandRow(id: r.int("id")!, playedAt: r.string("played_at") ?? "", game: Game(rawValue: r.string("game") ?? "") ?? .holdem,
                    label: r.string("label") ?? "", position: r.string("position") ?? "",
                    heroCards: (r.string("hero_cards") ?? "").split(separator: " ").map(String.init),
                    board: (r.string("board") ?? "").split(separator: " ").map(String.init),
                    potBB: r.double("pot_bb") ?? 0, netBB: r.double("hero_net_bb") ?? 0,
                    starred: r.bool("starred"), shared: r.string("source") == "shared", stackBB: r.double("stack_bb") ?? 0,
                    potType: r.string("pot_type") ?? "", line: r.string("line") ?? "", streets: r.string("streets") ?? "", tags: (r.string("tag_list") ?? "").split(separator: "\n").map(String.init).sorted(),
                    notes: r.string("notes") ?? "", players: r.string("flop_type") ?? "")
        }
    }

    public func detail(_ id: Int) throws -> HandDetail? {
        try locked {
            guard let r = try db.run("SELECT source, starred, notes, raw FROM hand JOIN hand_text ON hand_text.hand = hand.id WHERE id = ?", [id]).first,
                  let raw = r.string("raw") else { return nil }
            let shared = r.string("source") == "shared"
            guard let hand = try Self.read(raw, source: r.string("source")) else { return nil }
            let tags = try db.run("SELECT tag FROM hand_tag WHERE hand = ? ORDER BY tag", [id]).compactMap { $0.string("tag") }
            return HandDetail(row: id, hand: hand, notes: r.string("notes") ?? "", starred: r.bool("starred"), tags: tags, shared: shared)
        }
    }

    // MARK: - Statistics

    public func statistics(_ filter: HandFilter) throws -> Statistics {
        let (clause, values) = filter.sql()
        let sums = """
        COUNT(*) AS n, TOTAL(hero_net_bb) AS net, TOTAL(vpip) AS vpip, TOTAL(pfr) AS pfr, TOTAL(three_bet) AS tb,
        TOTAL(three_bet_chance) AS tbc, TOTAL(cbet) AS cb, TOTAL(cbet_chance) AS cbc, TOTAL(saw_flop) AS flop,
        TOTAL(went_sd) AS sd, TOTAL(won_sd) AS wsd, TOTAL(aggressive) AS agg, TOTAL(calls) AS calls,
        TOTAL(hero_net_bb > 0) AS won, TOTAL(hero_net_bb < 0) AS lost, TOTAL(MIN(hero_net_bb, 0)) AS lost_bb,
        TOTAL(MAX(hero_net_bb, 0)) AS won_bb
        """
        func group(_ r: Row, _ name: String) -> Statistics.Group {
            func v(_ key: String) -> Double { r.double(key) ?? 0 }
            return Statistics.Group(name: name, hands: Int(v("n")), netBB: v("net"), vpip: v("vpip"), pfr: v("pfr"),
                                    threeBet: v("tb"), threeBetChances: v("tbc"), cbet: v("cb"), cbetChances: v("cbc"),
                                    sawFlop: v("flop"), showdowns: v("sd"), showdownsWon: v("wsd"),
                                    aggressive: v("agg"), calls: v("calls"), won: Int(v("won")), lost: Int(v("lost")),
                                    wonBB: v("won_bb"), lostBB: v("lost_bb"))
        }
        return try locked {
            let total = group(try db.run("SELECT \(sums) FROM hand \(clause)", values)[0], "All")
            let positions = try db.run("SELECT position, \(sums) FROM hand \(clause) GROUP BY position", values)
                .map { group($0, $0.string("position") ?? "") }
            var running = 0.0
            var curve: [Double] = []
            for r in try db.run("SELECT hero_net_bb FROM hand \(clause) ORDER BY played_at, id", values) {
                running += r.double("hero_net_bb") ?? 0
                curve.append(running)
            }
            return Statistics(total: total, positions: positions, curve: curve)
        }
    }

    // MARK: - Your own marks

    public func setStarred(_ id: Int, _ on: Bool) throws { try locked { _ = try db.run("UPDATE hand SET starred = ? WHERE id = ?", [on, id]) } }
    public func setNotes(_ id: Int, _ notes: String) throws { try locked { _ = try db.run("UPDATE hand SET notes = ? WHERE id = ?", [notes, id]) } }

    public func addTag(_ id: Int, _ tag: String) throws {
        let name = Self.tagName(tag)
        guard !name.isEmpty else { return }
        try locked { _ = try db.run("INSERT OR IGNORE INTO hand_tag (hand, tag) VALUES (?, ?)", [id, name]) }
    }
    public func removeTag(_ id: Int, _ tag: String) throws { try locked { _ = try db.run("DELETE FROM hand_tag WHERE hand = ? AND tag = ?", [id, tag]) } }
    // MARK: - Many hands at once

    public func setStarred(_ ids: Set<Int>, _ on: Bool) throws {
        try each(ids) { try db.run("UPDATE hand SET starred = ? WHERE id = ?", [on, $0]) }
    }
    public func addTag(_ ids: Set<Int>, _ tag: String) throws {
        let name = Self.tagName(tag)
        guard !name.isEmpty else { return }
        try each(ids) { try db.run("INSERT OR IGNORE INTO hand_tag (hand, tag) VALUES (?, ?)", [$0, name]) }
    }
    /// Removes hands for good, with their text, labels and tags.
    public func delete(_ ids: Set<Int>) throws {
        try each(ids) { try db.run("DELETE FROM hand WHERE id = ?", [$0]) }
    }
    private func each(_ ids: Set<Int>, _ body: (Int) throws -> Void) throws {
        try locked { try db.transaction { for id in ids { try body(id) } } }
    }

    /// Makes a tag before any hand has it.
    /// Without a colour it gets the next one in turn. A tag you already have keeps its colour.
    public func createTag(_ tag: String, color: Int? = nil) throws {
        let name = Self.tagName(tag)
        guard !name.isEmpty else { return }
        try locked {
            if let color { _ = try db.run("INSERT OR IGNORE INTO tag (name, color) VALUES (?, ?)", [name, color]) }
            else { _ = try db.run("INSERT OR IGNORE INTO tag (name) VALUES (?)", [name]) }
        }
    }

    /// How many colours a tag can have; the app holds the colours themselves.
    public static let tagColorCount = 8

    public func setTagColor(_ tag: String, _ color: Int) throws {
        try locked { _ = try db.run("UPDATE tag SET color = ? WHERE name = ?", [color, tag]) }
    }

    public func tagColors() throws -> [String: Int] {
        let rows = try locked { try db.run("SELECT name, color FROM tag") }
        return Dictionary(uniqueKeysWithValues: rows.compactMap { r in r.string("name").map { ($0, r.int("color") ?? 0) } })
    }

    /// Every tag with the number of hands carrying it in each game; none for a tag not used yet.
    public func tagCounts() throws -> [(tag: String, games: [Game: Int])] {
        let rows = try locked {
            try db.run("""
            SELECT tag.name AS tag, game, COUNT(hand.id) AS n FROM tag
            LEFT JOIN hand_tag ON hand_tag.tag = tag.name LEFT JOIN hand ON hand.id = hand_tag.hand
            GROUP BY tag.name, game ORDER BY tag.name
            """)
        }
        var out: [(tag: String, games: [Game: Int])] = []
        for r in rows {
            guard let tag = r.string("tag") else { continue }
            if out.last?.tag != tag { out.append((tag, [:])) }
            if let game = r.string("game").flatMap(Game.init(rawValue:)) { out[out.count - 1].games[game] = r.int("n") ?? 0 }
        }
        return out
    }

    /// Renaming onto an existing tag merges the two.
    public func renameTag(_ old: String, to new: String) throws {
        let name = Self.tagName(new)
        guard !name.isEmpty, name != old else { return }
        try locked {
            try db.transaction {
                // First, so a new name keeps the old colour. Merging keeps the colour of the tag merged into.
                try db.run("INSERT OR IGNORE INTO tag (name, color) SELECT ?, color FROM tag WHERE name = ?", [name, old])
                try db.run("INSERT OR IGNORE INTO hand_tag (hand, tag) SELECT hand, ? FROM hand_tag WHERE tag = ?", [name, old])
                try db.run("DELETE FROM hand_tag WHERE tag = ?", [old])
                try db.run("DELETE FROM tag WHERE name = ?", [old])
            }
        }
    }

    public func deleteTag(_ tag: String) throws {
        try locked {
            try db.transaction {
                try db.run("DELETE FROM hand_tag WHERE tag = ?", [tag])
                try db.run("DELETE FROM tag WHERE name = ?", [tag])
            }
        }
    }

    public static func tagName(_ text: String) -> String { text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    public func allTags(game: Game? = nil) throws -> [String] {
        let sql = game == nil ? "SELECT name AS tag FROM tag ORDER BY name"
            : "SELECT DISTINCT tag FROM hand_tag JOIN hand ON hand.id = hand_tag.hand WHERE game = ? ORDER BY tag"
        return try locked { try db.run(sql, game.map { [$0.rawValue] } ?? []).compactMap { $0.string("tag") } }
    }

    public func gameCounts() throws -> [Game: Int] {
        let rows = try locked { try db.run("SELECT game, COUNT(*) AS n FROM hand GROUP BY game") }
        return Dictionary(uniqueKeysWithValues: rows.compactMap { r in
            r.string("game").flatMap(Game.init(rawValue:)).map { ($0, r.int("n") ?? 0) }
        })
    }

    /// The games you have hands for, in a fixed order.
    public func games() throws -> [Game] {
        let found = try locked { try db.run("SELECT DISTINCT game FROM hand").compactMap { $0.string("game") } }
        return Game.allCases.filter { found.contains($0.rawValue) }
    }

    /// The seats you have hands from in a game.
    public func seats(_ game: Game?) throws -> [String] {
        let sql = "SELECT DISTINCT position FROM hand WHERE position != ''" + (game == nil ? "" : " AND game = ?")
        let found = try locked { try db.run(sql, game.map { [$0.rawValue] } ?? []).compactMap { $0.string("position") } }
        let order = ["UTG", "UTG+1", "UTG+2", "MP", "MP1", "MP2", "MP3", "LJ", "HJ", "CO", "BTN", "BTN/SB", "SB", "BB"]
        return found.sorted { (order.firstIndex(of: $0) ?? 99) < (order.firstIndex(of: $1) ?? 99) }
    }

    public func latestGame() throws -> Game? {
        try locked { try db.run("SELECT game FROM hand ORDER BY played_at DESC LIMIT 1").first?.string("game") }.flatMap(Game.init(rawValue:))
    }

    public func savedViews() throws -> [SavedView] {
        try locked { try db.run("SELECT id, name, filter FROM saved_view ORDER BY name") }.compactMap { r in
            guard let data = r.string("filter")?.data(using: .utf8), let filter = try? JSONDecoder().decode(HandFilter.self, from: data) else { return nil }
            return SavedView(id: r.int("id")!, name: r.string("name") ?? "", filter: filter)
        }
    }
    public func saveView(_ name: String, _ filter: HandFilter) throws {
        let json = String(decoding: try JSONEncoder().encode(filter), as: UTF8.self)
        try locked { _ = try db.run("INSERT INTO saved_view (name, filter) VALUES (?, ?)", [name, json]) }
    }
    public func deleteView(_ id: Int) throws { try locked { _ = try db.run("DELETE FROM saved_view WHERE id = ?", [id]) } }
}
