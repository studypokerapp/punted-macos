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
    public var unrecognized: [String] = []
    public var failures: [String] = []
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
        CREATE INDEX IF NOT EXISTS hand_pot ON hand(pot_bb);
        CREATE TABLE IF NOT EXISTS hand_text (hand INTEGER PRIMARY KEY REFERENCES hand(id) ON DELETE CASCADE, raw TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS hand_label (kind TEXT NOT NULL, value TEXT NOT NULL,
          hand INTEGER NOT NULL REFERENCES hand(id) ON DELETE CASCADE, PRIMARY KEY (kind, value, hand)) WITHOUT ROWID;
        CREATE INDEX IF NOT EXISTS label_hand ON hand_label(hand);
        CREATE TABLE IF NOT EXISTS hand_tag (hand INTEGER NOT NULL REFERENCES hand(id) ON DELETE CASCADE, tag TEXT NOT NULL,
          PRIMARY KEY (hand, tag)) WITHOUT ROWID;
        CREATE TABLE IF NOT EXISTS saved_view (id INTEGER PRIMARY KEY, name TEXT NOT NULL, filter TEXT NOT NULL);
        """)
    }

    // MARK: - Import

    private struct Prepared: Sendable {
        let hand: Hand
        let analysis: Analysis
        let raw: String
    }

    public func importFiles(_ urls: [URL], progress: (@Sendable (Double) -> Void)? = nil) -> ImportReport {
        var report = ImportReport()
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
                                parsed.hands.count - fresh.count, parsed.unrecognized))
            }
            for (i, result) in results.all.enumerated() {
                guard let (hands, known, unrecognized) = result else { continue }
                report.duplicates += known
                report.unrecognized += unrecognized
                do {
                    var added = 0
                    try locked {
                        try db.transaction {
                            for p in hands {
                                if try insert(p.hand, p.analysis, raw: p.raw, source: "import", file: batch[i].name) { added += 1 }
                                else { report.duplicates += 1 }
                            }
                        }
                    }
                    report.added += added
                } catch {
                    report.failures.append("\(batch[i].name): \(error.localizedDescription)")
                }
            }
            start += width
            progress?(Double(min(start, texts.count)) / Double(texts.count))
        }
        return report
    }

    private final class Results: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var all: [([Prepared], Int, [String])?]
        init(count: Int) { all = Array(repeating: nil, count: count) }
        func set(_ i: Int, _ value: ([Prepared], Int, [String])) { lock.lock(); all[i] = value; lock.unlock() }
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
        for (kind, values) in [("shape", a.heroHandShapes), ("flop", a.heroFlopTags), ("turn", a.heroTurnTags), ("river", a.heroRiverTags)] {
            for value in values { try db.run("INSERT OR IGNORE INTO hand_label (kind, value, hand) VALUES (?,?,?)", [kind, value, id]) }
        }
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
            try db.run("SELECT id, played_at, game, label, position, hero_cards, board, pot_bb, hero_net_bb, starred, source FROM hand \(clause) ORDER BY \(order) LIMIT ?",
                       values + [limit])
        }
        return rows.map { r in
            HandRow(id: r.int("id")!, playedAt: r.string("played_at") ?? "", game: Game(rawValue: r.string("game") ?? "") ?? .holdem,
                    label: r.string("label") ?? "", position: r.string("position") ?? "",
                    heroCards: (r.string("hero_cards") ?? "").split(separator: " ").map(String.init),
                    board: (r.string("board") ?? "").split(separator: " ").map(String.init),
                    potBB: r.double("pot_bb") ?? 0, netBB: r.double("hero_net_bb") ?? 0,
                    starred: r.bool("starred"), shared: r.string("source") == "shared")
        }
    }

    public func detail(_ id: Int) throws -> HandDetail? {
        try locked {
            guard let r = try db.run("SELECT source, starred, notes, raw FROM hand JOIN hand_text ON hand_text.hand = hand.id WHERE id = ?", [id]).first,
                  let raw = r.string("raw") else { return nil }
            let shared = r.string("source") == "shared"
            let hand = shared ? try SharedHand.decode(Data(raw.utf8)).first?.hand() : Parser.parseHand(raw)
            guard let hand else { return nil }
            let tags = try db.run("SELECT tag FROM hand_tag WHERE hand = ? ORDER BY tag", [id]).compactMap { $0.string("tag") }
            return HandDetail(row: id, hand: hand, notes: r.string("notes") ?? "", starred: r.bool("starred"), tags: tags, shared: shared)
        }
    }

    // MARK: - Your own marks

    public func setStarred(_ id: Int, _ on: Bool) throws { try locked { _ = try db.run("UPDATE hand SET starred = ? WHERE id = ?", [on, id]) } }
    public func setNotes(_ id: Int, _ notes: String) throws { try locked { _ = try db.run("UPDATE hand SET notes = ? WHERE id = ?", [notes, id]) } }

    public func addTag(_ id: Int, _ tag: String) throws {
        let name = tag.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !name.isEmpty else { return }
        try locked { _ = try db.run("INSERT OR IGNORE INTO hand_tag (hand, tag) VALUES (?, ?)", [id, name]) }
    }
    public func removeTag(_ id: Int, _ tag: String) throws { try locked { _ = try db.run("DELETE FROM hand_tag WHERE hand = ? AND tag = ?", [id, tag]) } }
    public func allTags() throws -> [String] { try locked { try db.run("SELECT DISTINCT tag FROM hand_tag ORDER BY tag").compactMap { $0.string("tag") } } }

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
