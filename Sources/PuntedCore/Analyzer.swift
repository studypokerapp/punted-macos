import Foundation

public struct Sizing: Codable, Sendable, Equatable {
    public var player: String
    public var type: String
    public var amount: Double
    public var bucket: String
    public var isHero: Bool
}

public struct StreetStats: Sendable, Equatable {
    public var allIn = false
    public var checkRaise = false
    public var heroCheckRaise = false
    public var heroAction: String?
    public var heroBetSizing: String?
    public var betSizings: [Sizing] = []
    public var actionSeq: String?
}

public struct Analysis: Sendable, Equatable {
    public var potType = "limped"
    public var flopPlayerCount: Int?
    public var flopType: String?
    public var stackDepthBB: Double?
    public var heroCardRankKey: String?
    public var potSize: Double = 0
    public var potSizeBB: Double = 0
    public var flopTexture: String?
    public var flopHighCard: String?
    public var allInPreflop = false
    public var wentToShowdown = false
    public var heroWon = false
    public var flop = StreetStats(), turn = StreetStats(), river = StreetStats()
    public var heroFlopTags: [String] = [], heroTurnTags: [String] = [], heroRiverTags: [String] = []
    public var heroSuitedness: String?
    public var heroHandShapes: [String] = []
}

public enum Analyzer {
    /// Bump when the derived data changes, so stored hands get re-analysed.
    public static let version = 5

    /// Suit-agnostic key for a starting hand, high rank first: ["Kd","Ah"] -> "AK".
    public static func rankKey(_ cards: [String]) -> String? {
        let parsed = Card.list(cards)
        guard parsed.count >= 2, parsed.count <= 6 else { return nil }
        return String(parsed.map(\.rank).sorted(by: >).map(Card.rankChar))
    }

    private static func bucket(_ amount: Double, _ pot: Double, potLimit: Bool) -> String {
        // Pot limit can't overbet; a full-pot bet gets its own bucket.
        if potLimit && pot > 0 && amount / pot >= 0.95 { return "pot" }
        if pot <= 0 { return "unknown" }
        let pct = amount / pot
        return pct < 0.34 ? "small" : pct < 0.67 ? "medium" : pct <= 1.05 ? "large" : "overbet"
    }

    private static func walk(_ actions: [Action], pot: Double, hero: String, potLimit: Bool) -> (stats: StreetStats, pot: Double) {
        var pot = pot
        var stats = StreetStats()
        var contributed: [String: Double] = [:]
        var checked: Set<String> = []
        var heroSeq: [String] = [], seq: [String] = []

        for a in actions {
            let who = a.player ?? ""
            let isHero = who == hero
            let amount = a.amount ?? 0
            switch a.type {
            case .ante, .deadBlind, .cashDrop:
                pot += amount
            case .sb, .bb, .straddle:
                pot += amount
                contributed[who, default: 0] += amount
            case .check:
                checked.insert(who)
                if isHero { heroSeq.append("check") }
                seq.append("X")
            case .bet:
                let before = pot
                pot += amount
                contributed[who, default: 0] += amount
                stats.betSizings.append(Sizing(player: who, type: "bet", amount: amount,
                                               bucket: bucket(amount, before, potLimit: potLimit), isHero: isHero))
                if a.allin == true { stats.allIn = true }
                checked.remove(who)
                if isHero { heroSeq.append("bet") }
                seq.append("B" + (before > 0 ? String(Int(jsRound(amount / before * 100))) : ""))
            case .raise:
                let prior = contributed[who] ?? 0
                let increment = amount - prior
                let before = pot
                pot += increment
                contributed[who] = amount
                let checkRaise = checked.contains(who)
                if checkRaise {
                    stats.checkRaise = true
                    if isHero { stats.heroCheckRaise = true }
                }
                // Pot-limit measures the raise against the pot after calling, so 100% is "pot".
                var sized = increment, base = before
                if potLimit {
                    let by = a.by ?? 0
                    sized = by
                    base = before + (amount - by - prior)
                }
                stats.betSizings.append(Sizing(player: who, type: checkRaise ? "check_raise" : "raise", amount: round2(increment),
                                               bucket: bucket(sized, base, potLimit: potLimit), isHero: isHero))
                if a.allin == true { stats.allIn = true }
                checked.remove(who)
                if isHero { heroSeq.append("raise") }
                seq.append("R" + (base > 0 ? String(Int(jsRound(sized / base * 100))) : ""))
            case .call:
                pot += amount
                contributed[who, default: 0] += amount
                if a.allin == true { stats.allIn = true }
                checked.remove(who)
                if isHero { heroSeq.append("call") }
                seq.append("C")
            case .fold:
                checked.remove(who)
                if isHero { heroSeq.append("fold") }
                seq.append("F")
            default:
                break
            }
        }
        stats.heroAction = heroSeq.isEmpty ? nil : heroSeq.joined(separator: "_")
        stats.actionSeq = seq.isEmpty ? nil : seq.joined(separator: "-")
        stats.heroBetSizing = stats.betSizings.first { $0.isHero }?.bucket
        return (stats, pot)
    }

    public static func analyze(_ hand: Hand) -> Analysis {
        var out = Analysis()
        let bb = hand.bb == 0 ? 1 : hand.bb
        let preflop = hand.streets.preflop.actions
        let raises = preflop.filter { $0.type == .raise }.count
        out.potType = ["limped", "single_raised", "3bet", "4bet_plus"][min(raises, 3)]

        let folded = preflop.filter { $0.type == .fold }.count
        out.flopPlayerCount = hand.streets.flop.board.isEmpty ? nil : hand.players.count - folded
        out.flopType = out.flopPlayerCount.map { $0 == 2 ? "heads_up" : "multiway" }
        out.stackDepthBB = hand.hero.map { round1($0.startStack / bb) }
        out.heroCardRankKey = hand.heroCards.flatMap(rankKey)
        out.potSize = hand.summary.totalPot
        out.potSizeBB = round1(hand.summary.totalPot / bb)

        let flop = Card.list(hand.streets.flop.board)
        if flop.count == 3 {
            let suits = Set(flop.map(\.suit)).count
            out.flopTexture = suits == 1 ? "monotone" : suits == 2 ? "two_tone" : "rainbow"
            out.flopHighCard = String(Card.rankChar(flop.map(\.rank).max()!))
        }
        out.wentToShowdown = hand.summary.results.filter { $0.note.contains("showed") }.count >= 2
        out.heroWon = hand.summary.results.first { $0.name == hand.heroName }?.won ?? false

        let pre = walk(preflop, pot: 0, hero: hand.heroName, potLimit: hand.limitType.isPotLimit(preflop: true))
        out.allInPreflop = pre.stats.allIn
        var pot = pre.pot
        for name in ["flop", "turn", "river"] where !hand.streets[name].board.isEmpty {
            let result = walk(hand.streets[name].actions, pot: pot, hero: hand.heroName,
                              potLimit: hand.limitType.isPotLimit(preflop: false))
            pot = result.pot
            switch name {
            case "flop": out.flop = result.stats
            case "turn": out.turn = result.stats
            default: out.river = result.stats
            }
        }

        let hole = Card.list(hand.heroCards ?? [])
        let game = hand.gameType
        if game.isOmaha && !hole.isEmpty {
            let shape = Tags.shape(hole)
            out.heroSuitedness = shape.suitedness
            out.heroHandShapes = shape.shapes
        }
        if hole.count >= 2 && flop.count == 3 {
            var board = flop
            func tags(draws: Bool) -> [String] {
                var t = game.isOmaha ? Tags.omahaMade(hole, board) : Tags.holdemMade(hole, board)
                if draws { t += game.isOmaha ? Tags.omahaDraws(hole, board) : Tags.holdemDraws(hole, board) }
                if game.isHiLo { t += Tags.low(hole, board) }
                return t
            }
            out.heroFlopTags = tags(draws: true)
            if hand.streets.turn.board.count == 1 {
                board += Card.list(hand.streets.turn.board)
                out.heroTurnTags = tags(draws: true)
                if hand.streets.river.board.count == 1 {
                    board += Card.list(hand.streets.river.board)
                    out.heroRiverTags = tags(draws: false)
                }
            }
        }
        return out
    }
}

extension Analysis: Encodable {
    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }
    /// Flat keys matching the web app's analyser, for parity checks.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(potType, forKey: Key("potType"))
        try c.encodeIfPresent(flopPlayerCount, forKey: Key("flopPlayerCount"))
        try c.encodeIfPresent(flopType, forKey: Key("flopType"))
        try c.encodeIfPresent(stackDepthBB, forKey: Key("stackDepthBB"))
        try c.encodeIfPresent(heroCardRankKey, forKey: Key("heroCardRankKey"))
        try c.encode(potSize, forKey: Key("potSize"))
        try c.encode(potSizeBB, forKey: Key("potSizeBB"))
        try c.encodeIfPresent(flopTexture, forKey: Key("flopTexture"))
        try c.encodeIfPresent(flopHighCard, forKey: Key("flopHighCard"))
        try c.encode(allInPreflop, forKey: Key("allInPreflop"))
        try c.encode(wentToShowdown, forKey: Key("wentToShowdown"))
        try c.encode(heroWon, forKey: Key("heroWon"))
        for (name, s) in [("Flop", flop), ("Turn", turn), ("River", river)] {
            try c.encode(s.allIn, forKey: Key("allIn" + name))
            try c.encode(s.checkRaise, forKey: Key("checkRaise" + name))
            try c.encode(s.heroCheckRaise, forKey: Key("heroCheckRaise" + name))
            try c.encodeIfPresent(s.heroAction, forKey: Key("heroAction" + name))
            try c.encodeIfPresent(s.heroBetSizing, forKey: Key("heroBetSizing" + name))
            try c.encode(s.betSizings, forKey: Key("betSizings" + name))
            try c.encodeIfPresent(s.actionSeq, forKey: Key("actionSeq" + name))
        }
        try c.encode(heroFlopTags, forKey: Key("heroFlopTags"))
        try c.encode(heroTurnTags, forKey: Key("heroTurnTags"))
        try c.encode(heroRiverTags, forKey: Key("heroRiverTags"))
        try c.encodeIfPresent(heroSuitedness, forKey: Key("heroSuitedness"))
        try c.encode(heroHandShapes, forKey: Key("heroHandShapes"))
    }
}
