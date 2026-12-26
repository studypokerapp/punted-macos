/// Who did what after the flop, short enough for a cell in the list.
public enum StreetLine {
    public struct Move: Sendable, Equatable {
        public let position: String
        public let hero: Bool
        /// For example "check", "bet 50%" (of the pot) or "raise to 14bb".
        public let action: String
        public init(position: String, hero: Bool, action: String) {
            self.position = position; self.hero = hero; self.action = action
        }
    }

    /// The flop, turn and river of a hand.
    public static func moves(_ hand: Hand) -> [[Move]] {
        let positions = hand.positions
        let bb = hand.bb == 0 ? 1 : hand.bb
        var pot = 0.0
        return Streets.names.map { name -> [Move] in
            var put: [String: Double] = [:]
            var out: [Move] = []
            for a in hand.streets[name].actions {
                let player = a.player ?? "", amount = a.amount ?? 0
                var action: String?
                switch a.type {
                case .ante, .deadBlind, .cashDrop: pot += amount
                case .sb, .bb, .straddle: pot += amount; put[player, default: 0] += amount
                case .fold: action = "fold"
                case .check: action = "check"
                case .call: action = "call"; pot += amount; put[player, default: 0] += amount
                case .bet:
                    action = pot > 0 ? "bet \(Int(jsRound(amount / pot * 100)))%" : "bet"
                    pot += amount; put[player, default: 0] += amount
                case .raise:
                    let total = round1(amount / bb)
                    action = "raise to \(total == total.rounded() ? String(Int(total)) : String(total))bb"
                    pot += amount - put[player, default: 0]; put[player] = amount
                case .uncalledReturn: pot -= amount
                default: break
                }
                if let action {
                    out.append(Move(position: positions[player] ?? "?", hero: player == hand.heroName,
                                    action: a.allin == true ? action + " all-in" : action))
                }
            }
            return out
        }.dropFirst().map { $0 }
    }

    /// Stored as one string per hand, and read back only for the rows on screen.
    public static func encode(_ streets: [[Move]]) -> String {
        streets.map { $0.map { "\($0.position):\($0.hero ? 1 : 0):\($0.action)" }.joined(separator: ",") }
            .joined(separator: "|")
    }

    public static func decode(_ text: String) -> [[Move]] {
        let streets = text.split(separator: "|", omittingEmptySubsequences: false).map { street in
            street.split(separator: ",").compactMap { move -> Move? in
                let parts = move.split(separator: ":", maxSplits: 2).map(String.init)
                return parts.count == 3 ? Move(position: parts[0], hero: parts[1] == "1", action: parts[2]) : nil
            }
        }
        return streets.count == 3 ? streets : [[], [], []]
    }
}
