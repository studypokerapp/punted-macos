import Foundation

/// Best high hand. Hold'em may use any five cards; Omaha must use exactly two
/// from the hand and three from the board.
public enum Evaluator {
    public static func holdem(_ cards: [Card]) -> Score? {
        guard cards.count >= 5 else { return nil }
        return combinations(cards, 5).map { Score.five($0[0], $0[1], $0[2], $0[3], $0[4]) }.max()
    }

    public static func omaha(_ hole: [Card], _ board: [Card]) -> (score: Score, pair: (Card, Card))? {
        var best: (Score, (Card, Card))?
        let triples = combinations(board, 3)
        for pair in combinations(hole, 2) {
            for t in triples {
                let score = Score.five(pair[0], pair[1], t[0], t[1], t[2])
                if best == nil || score > best!.0 { best = (score, (pair[0], pair[1])) }
            }
        }
        return best
    }

    /// Eight-or-better low as a bit mask of its five ranks (ace is bit 1).
    /// Smaller is better. Nil when there is no qualifying low.
    public static func low(_ hole: [Card], _ board: [Card]) -> Int? {
        var best: Int?
        let triples = combinations(board, 3)
        for pair in combinations(hole, 2) {
            for t in triples {
                var mask = 0
                for card in [pair[0], pair[1], t[0], t[1], t[2]] {
                    let rank = card.rank == 14 ? 1 : card.rank
                    if rank > 8 { mask = 0; break }
                    mask |= 1 << rank
                }
                if mask.nonzeroBitCount == 5, best == nil || mask < best! { best = mask }
            }
        }
        return best
    }

    static func unseen(_ known: [Card]) -> [Card] {
        let seen = Set(known)
        var deck: [Card] = []
        for rank in 2...14 {
            for suit in 0..<4 where !seen.contains(Card(rank: rank, suit: suit)) { deck.append(Card(rank: rank, suit: suit)) }
        }
        return deck
    }

    /// True when no two cards hero can't see would beat this score.
    public static func isNuts(_ hole: [Card], _ board: [Card], _ score: Score) -> Bool {
        let triples = combinations(board, 3)
        let deck = unseen(hole + board)
        for i in deck.indices {
            for j in (i + 1)..<deck.count {
                for t in triples where Score.five(deck[i], deck[j], t[0], t[1], t[2]) > score { return false }
            }
        }
        return true
    }
}

public enum Tags {
    private static func distinctDesc(_ cards: [Card]) -> [Int] { Set(cards.map(\.rank)).sorted(by: >) }

    private static func pairTag(_ pairRank: Int, _ a: Int, _ b: Int, _ board: [Int], holdem: Bool) -> String {
        let pocket = a == b
        if pocket && a == pairRank { return pairRank > board[0] ? "overpair" : "underpair" }
        guard a == pairRank || b == pairRank else { return "board_pair_no_kicker" }
        let kicker = a == pairRank ? b : a
        switch board.firstIndex(of: pairRank) {
        case 0:
            if kicker >= 13 { return "top_pair_top_kicker" }
            let others = holdem ? board.filter { $0 != pairRank } : Array(board.dropFirst())
            return others.allSatisfy { kicker > $0 } ? "top_pair_good_kicker" : "top_pair_weak_kicker"
        case 1: return "second_pair"
        default: return "third_pair_or_worse"
        }
    }

    public static func holdemMade(_ hole: [Card], _ board: [Card]) -> [String] {
        guard hole.count >= 2, let score = Evaluator.holdem(hole + board) else { return [] }
        let pocket = hole[0].rank == hole[1].rank
        switch score.category {
        case .pair: return [pairTag(score.top, hole[0].rank, hole[1].rank, distinctDesc(board), holdem: true)]
        case .twoPair: return ["two_pair"]
        case .trips: return [pocket && hole[0].rank == score.top ? "set" : "trips"]
        case .straight: return ["straight"]
        case .flush: return ["flush"]
        case .fullHouse: return ["full_house"]
        case .quads: return ["quads"]
        case .straightFlush: return ["straight_flush"]
        case .highCard: return ["no_pair"]
        }
    }

    public static func holdemDraws(_ hole: [Card], _ board: [Card]) -> [String] {
        var tags: [String] = []
        let all = hole + board
        var suits: [Int: Int] = [:]
        var suitOrder: [Int] = []
        for c in all {
            if suits[c.suit] == nil { suitOrder.append(c.suit) }
            suits[c.suit, default: 0] += 1
        }
        for suit in suitOrder where suits[suit] == 4 && hole.contains(where: { $0.suit == suit }) { tags.append("flush_draw") }

        let known = Set(all.map(\.rank))
        let held = Set(hole.map(\.rank))
        var completions = 0
        for candidate in 2...14 where !known.contains(candidate) {
            var with = known.union([candidate])
            if with.contains(14) { with.insert(1) }
            for start in 1...10 {
                let run = start...(start + 4)
                if run.allSatisfy(with.contains), run.contains(where: { held.contains($0) || ($0 == 1 && held.contains(14)) }) {
                    completions += 1
                    break
                }
            }
        }
        if completions == 1 { tags.append("gutshot") } else if completions >= 2 { tags.append("oesd") }
        if tags.contains("flush_draw") && (tags.contains("oesd") || tags.contains("gutshot")) { tags.append("combo_draw") }
        return tags
    }

    // MARK: - Omaha

    private static func ranksWithAce(_ cards: [Card]) -> Int {
        var mask = 0
        for c in cards { mask |= 1 << c.rank }
        if mask & (1 << 14) != 0 { mask |= 1 << 1 }
        return mask
    }

    private static func heroStraightHigh(_ hole: [Card], _ board: [Card]) -> Int {
        let h = ranksWithAce(hole), b = ranksWithAce(board)
        for high in stride(from: 14, through: 5, by: -1) {
            let run = 0b11111 << (high - 4)
            // Two ranks of the run from the hand, the other three on the board.
            var held = h & run
            while held != 0 {
                let x = held & -held
                held &= held - 1
                var rest = held
                while rest != 0 {
                    let y = rest & -rest
                    rest &= rest - 1
                    if (run & ~(x | y)) & ~b == 0 { return high }
                }
            }
        }
        return 0
    }

    private static func nutStraightHigh(_ board: [Card]) -> Int {
        let b = ranksWithAce(board)
        for high in stride(from: 14, through: 5, by: -1) where (b & (0b11111 << (high - 4))).nonzeroBitCount >= 3 { return high }
        return 0
    }

    /// Ranks whose arrival gives hero a better straight. Ranks hero already holds
    /// still count, which is what makes wraps.
    static func straightDraw(_ hole: [Card], _ board: [Card]) -> (ranks: Int, outs: Int, allNut: Bool) {
        let current = heroStraightHigh(hole, board)
        let known = hole + board
        var ranks = 0, outs = 0, allNut = true
        for rank in 2...14 {
            let unseen = 4 - known.filter { $0.rank == rank }.count
            if unseen <= 0 { continue }
            let next = board + [Card(rank: rank, suit: 4)]
            let high = heroStraightHigh(hole, next)
            if high <= current { continue }
            ranks += 1
            outs += unseen
            if high < nutStraightHigh(next) { allNut = false }
        }
        return (ranks, outs, ranks > 0 && allNut)
    }

    private static func missingTopRank(_ board: [Card], _ suit: Int) -> Int {
        let on = Set(board.filter { $0.suit == suit }.map(\.rank))
        var rank = 14
        while on.contains(rank) { rank -= 1 }
        return rank
    }

    public static func omahaMade(_ hole: [Card], _ board: [Card]) -> [String] {
        guard let (score, pair) = Evaluator.omaha(hole, board) else { return [] }
        let ranks = distinctDesc(board)
        let (x, y) = pair
        let pocket = x.rank == y.rank
        var tags: [String] = []
        switch score.category {
        case .pair:
            tags.append(pairTag(score.top, x.rank, y.rank, ranks, holdem: false))
        case .twoPair:
            tags.append("two_pair")
            let topTwo = ranks.prefix(2)
            if !pocket && topTwo.contains(x.rank) && topTwo.contains(y.rank) { tags.append("top_two") }
            if pocket && x.rank > ranks[0] { tags.append("overpair") }
        case .trips:
            let set = pocket && x.rank == score.top
            tags.append(set ? "set" : "trips")
            if set && score.top == ranks[0] { tags.append("top_set") }
        case .straight:
            tags.append("straight")
            if score.top == nutStraightHigh(board) { tags.append("nut_straight") }
        case .flush:
            tags.append("flush")
            let top = missingTopRank(board, x.suit)
            if x.rank == top || y.rank == top { tags.append("nut_flush") }
        case .fullHouse: tags.append("full_house")
        case .quads: tags.append("quads")
        case .straightFlush: tags.append("straight_flush")
        case .highCard: tags.append("no_pair")
        }
        if score.category.rawValue >= Category.trips.rawValue && Evaluator.isNuts(hole, board, score) { tags.append("nuts") }
        return tags
    }

    public static func omahaDraws(_ hole: [Card], _ board: [Card]) -> [String] {
        guard board.count < 5, let best = Evaluator.omaha(hole, board) else { return [] }
        var tags: [String] = []
        let category = best.score.category.rawValue
        for suit in 0..<4 {
            let onBoard = board.filter { $0.suit == suit }.count
            let held = hole.filter { $0.suit == suit }
            let top = missingTopRank(board, suit)
            if onBoard == 2 && held.count >= 2 && category < Category.flush.rawValue {
                tags.append("flush_draw")
                if held.contains(where: { $0.rank == top }) { tags.append("nut_flush_draw") }
            }
            if onBoard >= 3 && held.count == 1 && held[0].rank == top { tags.append("nut_flush_blocker") }
        }
        if category < Category.straight.rawValue {
            let draw = straightDraw(hole, board)
            if draw.ranks == 1 { tags.append("gutshot") }
            else if draw.ranks == 2 { tags.append("oesd") }
            else if draw.ranks >= 3 {
                tags.append("wrap")
                if draw.outs >= 13 { tags.append("big_wrap") }
            }
            if draw.allNut { tags.append("nut_straight_draw") }
        }
        if tags.contains("flush_draw") && tags.contains(where: { ["gutshot", "oesd", "wrap"].contains($0) }) {
            tags.append("combo_draw")
        }
        return tags
    }

    /// Low-half tags for Hi/Lo games.
    public static func low(_ hole: [Card], _ board: [Card]) -> [String] {
        func isNutLow(_ mine: Int, _ board: [Card]) -> Bool {
            let others = Evaluator.unseen(hole + board).filter { $0.rank <= 8 || $0.rank == 14 }
            return Evaluator.low(others, board).map { mine <= $0 } ?? true
        }
        if let mine = Evaluator.low(hole, board) {
            return isNutLow(mine, board) ? ["low", "nut_low"] : ["low"]
        }
        guard board.count < 5 else { return [] }
        var draws = 0, allNut = true
        for rank in [14, 2, 3, 4, 5, 6, 7, 8] {
            guard let card = Evaluator.unseen(hole + board).first(where: { $0.rank == rank }),
                  let mine = Evaluator.low(hole, board + [card]) else { continue }
            draws += 1
            if !isNutLow(mine, board + [card]) { allNut = false }
        }
        return draws == 0 ? [] : allNut ? ["low_draw", "nut_low_draw"] : ["low_draw"]
    }

    /// Preflop structure of a 4-6 card hand, used by the hand-shape filters.
    public static func shape(_ cards: [Card]) -> (suitedness: String, shapes: [String]) {
        var counts: [Int: Int] = [:]
        for c in cards { counts[c.rank, default: 0] += 1 }
        let suits = (0..<4).map { s in cards.filter { $0.suit == s }.count }.sorted(by: >)
        let suitedness = suits[1] >= 2 ? "double_suited" : suits[0] >= 4 ? "mono_suited"
            : suits[0] == 3 ? "trip_suited" : suits[0] == 2 ? "single_suited" : "rainbow"

        var shapes: [String] = []
        let pairs = counts.values.filter { $0 == 2 }.count
        if counts[14, default: 0] >= 2 { shapes.append("aces") }
        if counts[13, default: 0] >= 2 { shapes.append("kings") }
        if pairs == 1 { shapes.append("one_pair") }
        if pairs >= 2 { shapes.append("double_paired") }
        if counts.values.contains(where: { $0 >= 3 }) { shapes.append("trips_in_hand") }
        let spans = combinations(counts.keys.sorted(), 4).map { $0[3] - $0[0] }
        if spans.contains(3) { shapes.append("rundown") }
        else if spans.contains(where: { $0 <= 5 }) { shapes.append("gapped_rundown") }
        if cards.allSatisfy({ $0.rank >= 10 }) { shapes.append("broadway") }
        if cards.contains(where: { a in a.rank == 14 && cards.contains { $0 != a && $0.suit == a.suit } }) { shapes.append("suited_ace") }
        return (suitedness, shapes)
    }
}
