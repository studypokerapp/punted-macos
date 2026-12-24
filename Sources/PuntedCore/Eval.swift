import Foundation

public struct Card: Hashable, Sendable {
    public let rank: Int  // 2...14
    public let suit: Int  // index into "shdc"

    public init(rank: Int, suit: Int) { self.rank = rank; self.suit = suit }

    public init?(_ text: String) {
        let chars = Array(text)
        guard chars.count == 2,
              let r = "23456789TJQKA".firstIndex(of: chars[0]),
              let s = "shdc".firstIndex(of: chars[1]) else { return nil }
        rank = "23456789TJQKA".distance(from: "23456789TJQKA".startIndex, to: r) + 2
        suit = "shdc".distance(from: "shdc".startIndex, to: s)
    }

    public static func list(_ strings: [String]) -> [Card] { strings.compactMap(Card.init) }
    public static func rankChar(_ rank: Int) -> Character { Array("23456789TJQKA")[rank - 2] }
}

public enum Category: Int, Sendable {
    case highCard, pair, twoPair, trips, straight, flush, fullHouse, quads, straightFlush
}

/// A five-card hand's strength packed into one comparable integer:
/// the category, then up to five tiebreak ranks.
public struct Score: Comparable, Sendable {
    public let value: Int
    public var category: Category { Category(rawValue: value >> 20)! }
    public var top: Int { (value >> 16) & 15 }
    public static func < (a: Score, b: Score) -> Bool { a.value < b.value }

    public static func five(_ a: Card, _ b: Card, _ c: Card, _ d: Card, _ e: Card) -> Score {
        var histogram: UInt64 = 0
        var mask = 0
        func count(_ card: Card) {
            histogram &+= 1 << UInt64(card.rank * 4)
            mask |= 1 << card.rank
        }
        count(a); count(b); count(c); count(d); count(e)
        let flush = a.suit == b.suit && a.suit == c.suit && a.suit == d.suit && a.suit == e.suit
        var straightHigh = 0
        if mask.nonzeroBitCount == 5 {
            let low = mask.trailingZeroBitCount
            if mask >> low == 0b11111 { straightHigh = low + 4 }
            else if mask == (1 << 14 | 0b111100) { straightHigh = 5 }
        }

        // Tiebreaks: ranks ordered by how often they appear, then by rank.
        var tiebreak = 0
        var used = 0
        var most = 0
        var second = 0
        for count in stride(from: 4, through: 1, by: -1) {
            var rest = mask
            while rest != 0 {
                let rank = Int.bitWidth - 1 - rest.leadingZeroBitCount
                rest &= ~(1 << rank)
                if Int((histogram >> UInt64(rank * 4)) & 15) != count { continue }
                if used == 0 { most = count } else if used == 1 { second = count }
                tiebreak |= rank << (16 - used * 4)
                used += 1
            }
        }

        let category: Category =
            straightHigh > 0 && flush ? .straightFlush
            : most == 4 ? .quads
            : most == 3 && second == 2 ? .fullHouse
            : flush ? .flush
            : straightHigh > 0 ? .straight
            : most == 3 ? .trips
            : most == 2 && second == 2 ? .twoPair
            : most == 2 ? .pair
            : .highCard
        if straightHigh > 0 { tiebreak = straightHigh << 16 }
        return Score(value: category.rawValue << 20 | tiebreak)
    }
}

public func combinations<T>(_ items: [T], _ k: Int) -> [[T]] {
    var out: [[T]] = []
    var combo: [T] = []
    func go(_ start: Int) {
        if combo.count == k { out.append(combo); return }
        guard start < items.count else { return }
        for i in start..<items.count {
            combo.append(items[i]); go(i + 1); combo.removeLast()
        }
    }
    go(0)
    return out
}
