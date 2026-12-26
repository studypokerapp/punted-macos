import Foundation

/// Turns a hand into the steps the replayer walks through.
public struct Replay: Sendable {
    public struct Step: Sendable, Equatable {
        public enum Kind: Sendable, Equatable { case start, street(String, [String]), action(Action) }
        public var kind: Kind
        public var street: String
        public var percent: Int?
    }

    public struct State: Sendable {
        public var stacks: [String: Double] = [:]
        public var folded: Set<String> = []
        public var shown: [String: [String]] = [:]
        public var pot: Double = 0
        public var board: [String] = []
        public var runouts: [(label: String, cards: [String])] = []
        public var bets: [String: Double] = [:]
        public var last: [String: Action] = [:]
        public var actor: String?
    }

    public let hand: Hand
    public let positions: [String: String]
    private let events: [Step]
    /// Indexes into `events` of the steps a person steps through (no antes, blinds or folds).
    private let visible: [Int]

    private static let hidden: Set<ActionType> = [.ante, .fold, .sb, .bb, .deadBlind, .cashoutPaid]

    public init(_ hand: Hand) {
        self.hand = hand
        positions = hand.positions
        var list = [Step(kind: .start, street: "preflop")]
        var pot = 0.0
        var bets: [String: Double] = [:]
        for name in Streets.names {
            let street = hand.streets[name]
            if name != "preflop" && !street.board.isEmpty {
                list.append(Step(kind: .street(name, street.board), street: name))
                bets = [:]
            }
            for a in street.actions {
                var step = Step(kind: .action(a), street: name)
                let who = a.player ?? ""
                let amount = a.amount ?? 0
                switch a.type {
                case .ante, .deadBlind, .cashDrop: pot += amount
                case .sb, .bb, .straddle, .call: pot += amount; bets[who, default: 0] += amount
                case .bet:
                    if pot > 0 { step.percent = Int(jsRound(amount / pot * 100)) }
                    pot += amount; bets[who, default: 0] += amount
                case .raise:
                    let prior = bets[who] ?? 0
                    let increment = amount - prior
                    let potLimit = hand.limitType.isPotLimit(preflop: name == "preflop")
                    let by = a.by ?? 0
                    let sized = potLimit ? by : increment
                    let base = potLimit ? pot + (amount - by - prior) : pot
                    if base > 0 { step.percent = Int(jsRound(sized / base * 100)) }
                    pot += increment; bets[who] = amount
                case .uncalledReturn, .collected: pot -= amount
                default: break
                }
                list.append(step)
            }
        }
        events = list
        visible = list.indices.filter {
            if case .action(let a) = list[$0].kind { return !Replay.hidden.contains(a.type) }
            return true
        }
    }

    public var count: Int { visible.count }
    public var steps: [Step] { visible.map { events[$0] } }

    public func state(at step: Int) -> State {
        var s = State()
        for p in hand.players { s.stacks[p.name] = p.startStack }
        let upto = visible[min(max(step, 0), visible.count - 1)]
        for i in 0...upto {
            switch events[i].kind {
            case .start: break
            case .street(_, let cards):
                s.board += cards
                s.bets = [:]; s.last = [:]; s.actor = nil
            case .action(let a):
                let who = a.player ?? ""
                let amount = a.amount ?? 0
                if i == upto && !Replay.hidden.contains(a.type) { s.actor = a.player }
                switch a.type {
                case .ante, .deadBlind: s.stacks[who, default: 0] -= amount; s.pot += amount
                case .cashDrop: s.pot += amount
                case .sb, .bb, .straddle, .call, .bet:
                    s.stacks[who, default: 0] -= amount; s.pot += amount; s.bets[who, default: 0] += amount
                    if a.type == .call || a.type == .bet { s.last[who] = a }
                case .raise:
                    let increment = amount - (s.bets[who] ?? 0)
                    s.stacks[who, default: 0] -= increment; s.pot += increment; s.bets[who] = amount
                    s.last[who] = a
                case .fold: s.folded.insert(who)
                case .check: s.last[who] = a
                case .shows: s.shown[who] = a.cards; s.last[who] = a
                case .uncalledReturn:
                    s.stacks[who, default: 0] += amount; s.pot -= amount; s.last[who] = a
                    s.bets[who] = s.bets[who].flatMap { round2($0 - amount) > 0 ? round2($0 - amount) : nil }
                case .collected:
                    s.stacks[who, default: 0] += amount; s.pot -= amount; s.last[who] = a
                    s.bets = [:]
                case .cashoutReceived: s.stacks[who, default: 0] += amount; s.last[who] = a
                case .cashoutPaid: s.stacks[who, default: 0] -= amount
                case .runout:
                    let label = (a.description ?? "").split(separator: " ").prefix(2).joined(separator: " ")
                    let cards = a.cards ?? []
                    if let at = s.runouts.firstIndex(where: { $0.label == label }) {
                        s.runouts[at].cards += cards.filter { !s.runouts[at].cards.contains($0) }
                    } else {
                        s.runouts.append((label, cards))
                    }
                }
            }
        }
        s.pot = round2(s.pot)
        return s
    }

    /// Whatever is left once the winners have collected is the house's cut.
    public func isRake(at step: Int, _ state: State) -> Bool {
        step == count - 1 && state.pot > 0 && hand.allActions.contains { $0.type == .collected }
    }
}

public struct Amounts: Sendable {
    public var inBB: Bool
    public let bb: Double
    public let currency: String
    public let cash: Bool

    public init(_ hand: Hand, inBB: Bool) {
        self.inBB = inBB; bb = hand.bb; currency = hand.currency ?? ""; cash = hand.format == "cash"
    }

    public func text(_ n: Double) -> String {
        if inBB && bb > 0 { return "\(round1(n / bb).formatted(.number.precision(.fractionLength(0...1)))) bb" }
        return currency + round2(n).formatted(.number.precision(.fractionLength((cash ? 2 : 0)...2)))
    }
}
