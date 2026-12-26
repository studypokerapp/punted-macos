import Foundation
import PuntedCore

/// Everything the library can be narrowed by. Codable so it can be saved as a view.
public struct HandFilter: Codable, Equatable, Sendable {
    public enum Sort: String, Codable, CaseIterable, Sendable { case date = "played_at", pot = "pot_bb", stack = "stack_bb", result = "hero_net_bb" }

    public var game: Game?
    public var format: String?
    public var potMin: Double?
    public var potMax: Double?
    public var stackMin: Double?
    public var stackMax: Double?
    public var heroCards = ""
    public var withinDays: Int?
    public var starredOnly = false
    public var sharedOnly = false
    public var tags: Set<String> = []
    public var potTypes: Set<String> = []
    public var flopTypes: Set<String> = []
    public var textures: Set<String> = []
    public var highCards: Set<String> = []
    public var suitedness: Set<String> = []
    public var shapes: Set<String> = []
    public var flopStrength: Set<String> = []
    public var turnStrength: Set<String> = []
    public var riverStrength: Set<String> = []
    public var showdown: Bool?
    public var heroWon: Bool?
    /// True: only hands where you saw the flop. False: only hands that ended for you before it. Nil: both.
    public var sawFlop: Bool?
    /// In or out of position after the flop; nil means either.
    public var inPosition: Bool?
    /// Seats such as BTN or BB.
    public var seats: Set<String> = []
    /// cash_drop, bomb_pot, extra_blind: see `Extra`.
    public var extras: Set<String> = []
    public var preflopActions: Set<String> = []
    public var flopActions: Set<String> = []
    public var turnActions: Set<String> = []
    public var riverActions: Set<String> = []
    public var sort = Sort.date
    public var ascending = false

    public init() {}

    /// Saved views written by older versions lack the newer keys.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ key: CodingKeys) throws -> T? { try c.decodeIfPresent(T.self, forKey: key) }
        game = try get(.game); format = try get(.format)
        potMin = try get(.potMin); potMax = try get(.potMax)
        stackMin = try get(.stackMin); stackMax = try get(.stackMax)
        heroCards = try get(.heroCards) ?? ""
        withinDays = try get(.withinDays)
        starredOnly = try get(.starredOnly) ?? false
        sharedOnly = try get(.sharedOnly) ?? false
        tags = try get(.tags) ?? []
        potTypes = try get(.potTypes) ?? []
        flopTypes = try get(.flopTypes) ?? []
        textures = try get(.textures) ?? []
        highCards = try get(.highCards) ?? []
        suitedness = try get(.suitedness) ?? []
        shapes = try get(.shapes) ?? []
        flopStrength = try get(.flopStrength) ?? []
        turnStrength = try get(.turnStrength) ?? []
        riverStrength = try get(.riverStrength) ?? []
        showdown = try get(.showdown); heroWon = try get(.heroWon)
        sawFlop = try get(.sawFlop)
        // Views saved before there was a preflop-only choice.
        if try decoder.container(keyedBy: OldKeys.self).decodeIfPresent(Bool.self, forKey: .postflopOnly) == true { sawFlop = true }
        inPosition = try get(.inPosition)
        seats = try get(.seats) ?? []
        extras = try get(.extras) ?? []
        preflopActions = try get(.preflopActions) ?? []
        flopActions = try get(.flopActions) ?? []
        turnActions = try get(.turnActions) ?? []
        riverActions = try get(.riverActions) ?? []
        sort = try get(.sort) ?? .date
        ascending = try get(.ascending) ?? false
    }

    private enum OldKeys: String, CodingKey { case postflopOnly }

    /// The same game and sort order with every filter removed.
    public func cleared() -> HandFilter {
        var f = HandFilter()
        f.game = game; f.sort = sort; f.ascending = ascending
        return f
    }

    public static let madeStrengths = ["nuts", "straight_flush", "quads", "full_house", "nut_flush", "flush", "nut_straight",
        "straight", "top_set", "set", "trips", "top_two", "two_pair", "overpair", "top_pair_top_kicker", "top_pair_good_kicker",
        "top_pair_weak_kicker", "underpair", "second_pair", "third_pair_or_worse", "board_pair_no_kicker", "no_pair"]
    public static let drawStrengths = ["combo_draw", "big_wrap", "wrap", "oesd", "gutshot", "nut_straight_draw", "nut_flush_draw",
        "flush_draw", "nut_flush_blocker"]
    public static let lowStrengths = ["low", "nut_low", "low_draw", "nut_low_draw"]

    /// The made hands, draws and lows that can actually occur in a game on a street.
    public static func strengths(_ game: Game?, river: Bool) -> (made: [String], draws: [String], lows: [String]) {
        let holdem = game == .holdem
        let omahaOnly: Set = ["nuts", "nut_flush", "nut_straight", "top_set", "top_two", "wrap", "big_wrap", "nut_straight_draw",
                              "nut_flush_draw", "nut_flush_blocker"]
        func keep(_ list: [String]) -> [String] { holdem ? list.filter { !omahaOnly.contains($0) } : list }
        let lows = game?.isHiLo == true ? lowStrengths.filter { !river || !$0.hasSuffix("draw") } : []
        return (keep(madeStrengths), river ? [] : keep(drawStrengths), lows)
    }

    /// Drops choices the game can't produce, so nothing hidden narrows the list after switching games.
    public func adapted() -> HandFilter {
        var f = self
        if game == .holdem { f.suitedness = []; f.shapes = [] }
        // You did nothing after the flop in a hand you never saw it in.
        if sawFlop == false {
            f.inPosition = nil
            f.flopActions = []; f.turnActions = []; f.riverActions = []
            f.flopStrength = []; f.turnStrength = []; f.riverStrength = []
        }
        guard game != nil else { return f }
        func possible(_ set: Set<String>, river: Bool) -> Set<String> {
            let s = Self.strengths(game, river: river)
            return set.intersection(s.made + s.draws + s.lows)
        }
        f.flopStrength = possible(flopStrength, river: false)
        f.turnStrength = possible(turnStrength, river: false)
        f.riverStrength = possible(riverStrength, river: true)
        return f
    }

    /// How many filters are on, not counting the game.
    public var activeCount: Int {
        var n = [format != nil, potMin != nil || potMax != nil, stackMin != nil || stackMax != nil, !heroCards.isEmpty,
                 withinDays != nil, starredOnly, sharedOnly, showdown != nil, heroWon != nil, sawFlop != nil, inPosition != nil].filter { $0 }.count
        n += [seats, tags, potTypes, flopTypes, textures, highCards, suitedness, shapes, flopStrength, turnStrength, riverStrength,
              preflopActions, flopActions, turnActions, riverActions, extras].filter { !$0.isEmpty }.count
        return n
    }

    func sql(now: Date = Date()) -> (where: String, values: [Any?]) {
        var parts: [String] = []
        var values: [Any?] = []
        func add(_ clause: String, _ value: Any?...) { parts.append(clause); values += value }
        func anyOf(_ column: String, _ set: Set<String>) {
            guard !set.isEmpty else { return }
            parts.append("\(column) IN (\(set.map { _ in "?" }.joined(separator: ",")))")
            values += set.sorted()
        }
        func label(_ kind: String, _ set: Set<String>) {
            guard !set.isEmpty else { return }
            parts.append("id IN (SELECT hand FROM hand_label WHERE kind = '\(kind)' AND value IN (\(set.map { _ in "?" }.joined(separator: ","))))")
            values += set.sorted()
        }

        if let game { add("game = ?", game.rawValue) }
        if let format { add("format = ?", format) }
        if let potMin { add("pot_bb >= ?", potMin) }
        if let potMax { add("pot_bb <= ?", potMax) }
        if let stackMin { add("stack_bb >= ?", stackMin) }
        if let stackMax { add("stack_bb <= ?", stackMax) }

        // Ranks only need to appear in order: "AA" finds every hand with two aces.
        let typed = heroCards.uppercased().replacingOccurrences(of: "10", with: "T").filter { "23456789TJQKA".contains($0) }
        if !typed.isEmpty && typed.count <= 6 {
            let order = "23456789TJQKA"
            let sorted = typed.sorted { order.firstIndex(of: $0)! > order.firstIndex(of: $1)! }
            add("rank_key LIKE ?", "%" + sorted.map(String.init).joined(separator: "%") + "%")
        }
        if let withinDays {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy/MM/dd HH:mm:ss"
            add("played_at >= ?", f.string(from: now.addingTimeInterval(-Double(withinDays) * 86400)))
        }
        if starredOnly { add("starred = 1") }
        if sharedOnly { add("source = 'shared'") }
        if !tags.isEmpty {
            parts.append("id IN (SELECT hand FROM hand_tag WHERE tag IN (\(tags.map { _ in "?" }.joined(separator: ","))))")
            values += tags.sorted()
        }
        anyOf("position", seats)
        anyOf("pot_type", potTypes)
        anyOf("flop_type", flopTypes)
        anyOf("flop_texture", textures)
        anyOf("flop_high", highCards)
        anyOf("suitedness", suitedness)
        label("shape", shapes)
        label("flop", flopStrength)
        label("turn", turnStrength)
        label("river", riverStrength)
        if let showdown { add("showdown = ?", showdown) }
        if let sawFlop { add("saw_flop = ?", sawFlop) }
        if let inPosition { add("in_position = ?", inPosition) }
        label("extra", extras)
        label("act_pre", preflopActions)
        label("act_flop", flopActions)
        label("act_turn", turnActions)
        label("act_river", riverActions)
        if let heroWon { add("hero_won = ?", heroWon) }
        return (parts.isEmpty ? "" : "WHERE " + parts.joined(separator: " AND "), values)
    }
}
