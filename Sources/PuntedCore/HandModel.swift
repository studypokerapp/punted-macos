import Foundation

public enum ActionType: String, Codable, Sendable {
    case ante, sb, bb, straddle, check, fold, call, bet, raise, shows, collected, runout
    case deadBlind = "dead_blind"
    case cashDrop = "cash_drop"
    case uncalledReturn = "uncalled_return"
    case cashoutReceived = "cashout_received"
    case cashoutPaid = "cashout_paid"
}

public struct Action: Codable, Sendable, Equatable {
    public var player: String?
    public var type: ActionType
    public var amount: Double?
    public var by: Double?
    public var allin: Bool?
    public var cards: [String]?
    public var description: String?

    public init(_ type: ActionType, player: String? = nil, amount: Double? = nil, by: Double? = nil,
                allin: Bool? = nil, cards: [String]? = nil, description: String? = nil) {
        self.type = type; self.player = player; self.amount = amount; self.by = by
        self.allin = allin; self.cards = cards; self.description = description
    }
}

public struct Street: Codable, Sendable, Equatable {
    public var board: [String] = []
    public var actions: [Action] = []
    public init() {}
}

public struct Streets: Codable, Sendable, Equatable {
    public var preflop = Street()
    public var flop = Street()
    public var turn = Street()
    public var river = Street()
    public init() {}

    public static let names = ["preflop", "flop", "turn", "river"]
    public subscript(_ name: String) -> Street {
        get {
            switch name {
            case "flop": flop
            case "turn": turn
            case "river": river
            default: preflop
            }
        }
        set {
            switch name {
            case "flop": flop = newValue
            case "turn": turn = newValue
            case "river": river = newValue
            default: preflop = newValue
            }
        }
    }
}

public struct Player: Codable, Sendable, Equatable {
    public var seat: Int
    public var name: String
    public var startStack: Double
    public var isHero: Bool
    public init(seat: Int, name: String, startStack: Double, isHero: Bool) {
        self.seat = seat; self.name = name; self.startStack = startStack; self.isHero = isHero
    }
}

public struct Shown: Codable, Sendable, Equatable {
    public var player: String
    public var cards: [String]
    public var description: String?
}

public struct SeatResult: Codable, Sendable, Equatable {
    public var seat: Int
    public var name: String
    public var note: String
    public var won: Bool
    public init(seat: Int, name: String, note: String, won: Bool) {
        self.seat = seat; self.name = name; self.note = note; self.won = won
    }
}

public struct Summary: Codable, Sendable, Equatable {
    public var totalPot: Double = 0
    public var rake: Double = 0
    public var fees: Double = 0
    public var board: [String] = []
    public var results: [SeatResult] = []
    public init() {}
}

public struct Hand: Codable, Sendable, Equatable {
    public var handId = ""
    public var tournamentId: String?
    public var gameLabel = ""
    public var gameType = Game.holdem
    public var limitType = LimitType.noLimit
    public var format = "cash"
    public var currency: String?
    public var level: Int?
    public var sb: Double = 0
    public var bb: Double = 0
    public var ante: Double = 0
    public var dateTime = ""
    public var tableName: String?
    public var maxSeats: Int?
    public var buttonSeat: Int?
    public var players: [Player] = []
    public var heroName = "Hero"
    public var heroCards: [String]?
    public var streets = Streets()
    public var board: [String] = []
    public var showdown: [Shown] = []
    public var summary = Summary()

    public init() {}

    public var hero: Player? { players.first(where: \.isHero) }
    public var allActions: [Action] { Streets.names.flatMap { streets[$0].actions } }

    /// What hero won or lost in this hand, including EV cashout.
    public var heroNet: Double {
        var net = 0.0
        var bets = 0.0 // hero's chips already in on this street
        for name in Streets.names {
            bets = 0
            for a in streets[name].actions where a.player == heroName {
                let amount = a.amount ?? 0
                switch a.type {
                case .ante, .deadBlind: net -= amount
                case .sb, .bb, .straddle, .call, .bet: net -= amount; bets += amount
                case .raise: net -= amount - bets; bets = amount
                case .uncalledReturn, .collected, .cashoutReceived: net += amount
                case .cashoutPaid: net -= amount
                default: break
                }
            }
        }
        return round2(net)
    }

    /// Position label for each player, worked out from who posted the blinds.
    public var positions: [String: String] {
        let seated = players.sorted { $0.seat < $1.seat }
        let n = seated.count
        guard n > 1 else { return [:] }
        let blinds = streets.preflop.actions
        let sbName = blinds.first { $0.type == .sb }?.player
        let bbName = blinds.first { $0.type == .bb }?.player
        func rotated(_ start: Int) -> [Player] { Array(seated[start...]) + Array(seated[..<start]) }

        if n == 2 {
            let btn = seated.firstIndex { $0.name != bbName } ?? 0
            let order = rotated(btn)
            return [order[0].name: "BTN/SB", order[1].name: "BB"]
        }
        let late = [[], ["UTG"], ["UTG", "CO"], ["UTG", "HJ", "CO"], ["UTG", "UTG+1", "HJ", "CO"],
                    ["UTG", "UTG+1", "MP", "HJ", "CO"], ["UTG", "UTG+1", "UTG+2", "LJ", "HJ", "CO"],
                    ["UTG", "UTG+1", "UTG+2", "MP", "LJ", "HJ", "CO"]]
        var labels: [String: String] = [:]
        if let bbName, let bbIndex = seated.firstIndex(where: { $0.name == bbName }) {
            // Clockwise from the seat after the big blind.
            var rest = rotated((bbIndex + 1) % n).dropLast().map { $0 }
            labels[bbName] = "BB"
            if let sbName, rest.last?.name == sbName { labels[sbName] = "SB"; rest.removeLast() }
            if let button = rest.popLast() { labels[button.name] = "BTN" }
            let names = rest.count < late.count ? late[rest.count] : rest.indices.map { "MP\($0 + 1)" }
            for (player, label) in zip(rest, names) { labels[player.name] = label }
            return labels
        }
        let order = rotated(seated.firstIndex { $0.seat == buttonSeat } ?? 0)
        for (i, p) in order.enumerated() {
            if i < 3 { labels[p.name] = ["BTN", "SB", "BB"][i] }
            else { let l = late[min(n - 3, late.count - 1)]; labels[p.name] = i - 3 < l.count ? l[i - 3] : "MP\(i)" }
        }
        return labels
    }
}
