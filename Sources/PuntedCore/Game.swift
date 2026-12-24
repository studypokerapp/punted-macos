import Foundation

public enum Game: String, Codable, CaseIterable, Sendable {
    case holdem, plo4, plo5, plo6
    case plo4hl, plo5hl, plo6hl

    public var holeCards: Int {
        switch self {
        case .holdem: 2
        case .plo4, .plo4hl: 4
        case .plo5, .plo5hl: 5
        case .plo6, .plo6hl: 6
        }
    }
    public var isOmaha: Bool { self != .holdem }
    public var isHiLo: Bool { self == .plo4hl || self == .plo5hl || self == .plo6hl }
    public var label: String {
        switch self {
        case .holdem: "Hold'em"
        case .plo4: "PLO4"
        case .plo5: "PLO5"
        case .plo6: "PLO6"
        case .plo4hl: "PLO Hi/Lo"
        case .plo5hl: "PLO5 Hi/Lo"
        case .plo6hl: "PLO6 Hi/Lo"
        }
    }

    /// Picks the variant from the header's game name and the number of cards dealt.
    /// Returns nil for games we don't support (Short Deck and the like).
    public static func detect(name: String, cards: Int) -> Game? {
        if name == "Hold'em" { return .holdem }
        let n = name.lowercased()
        guard n.hasPrefix("omaha") || n.hasPrefix("plo") || n.contains("card omaha") else { return nil }
        var size = cards
        if size < 4 || size > 6 { size = n.contains("6") ? 6 : n.contains("5") ? 5 : 4 }
        let hiLo = n.contains("hi/lo") || n.contains("hi-lo")
        switch size {
        case 5: return hiLo ? .plo5hl : .plo5
        case 6: return hiLo ? .plo6hl : .plo6
        default: return hiLo ? .plo4hl : .plo4
        }
    }
}

public enum LimitType: String, Codable, Sendable {
    case noLimit = "no_limit"
    case potLimit = "pot_limit"
    case fixedLimit = "fixed_limit"
    /// GGPoker's "Omaha (NL postflop)": pot limit before the flop, no limit after.
    case potLimitPreflop = "nl_postflop"

    public func isPotLimit(preflop: Bool) -> Bool {
        self == .potLimit || (self == .potLimitPreflop && preflop)
    }
}

/// Rounds like JavaScript's Math.round, so numbers match the web app exactly.
public func jsRound(_ x: Double) -> Double { (x + 0.5).rounded(.down) }
public func round2(_ x: Double) -> Double { jsRound(x * 100) / 100 }
public func round1(_ x: Double) -> Double { jsRound(x * 10) / 10 }
