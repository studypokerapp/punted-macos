import Foundation

/// Builds a hand typed in by hand: it knows whose turn it is, what they may do,
/// and when the next board cards are due. Undo is replaying all moves but the last.
public struct HandBuilder: Sendable {
    public struct Setup: Sendable, Equatable {
        public var game = Game.holdem
        public var players = 6
        public var sb = 0.5
        public var bb = 1.0
        /// Every player starts with this much.
        public var stack = 100.0
        public var heroPosition = "BTN"
        public var heroCards: [String] = []

        public init() {}

        /// Seats in order, clockwise from the button.
        public var positions: [String] {
            if players <= 2 { return ["BTN", "BB"] }
            let late = [[], ["UTG"], ["UTG", "CO"], ["UTG", "HJ", "CO"], ["UTG", "UTG+1", "HJ", "CO"],
                        ["UTG", "UTG+1", "MP", "HJ", "CO"], ["UTG", "UTG+1", "UTG+2", "LJ", "HJ", "CO"]]
            return ["BTN", "SB", "BB"] + late[min(players, 9) - 3]
        }
    }

    public enum Move: Sendable, Equatable {
        case fold, check, call
        /// The street total you bet or raise to.
        case bet(Double)
        case board([String])
    }

    public enum Stage: Sendable, Equatable {
        /// The position to act.
        case act(String)
        /// This many board cards are due.
        case board(Int)
        /// Choose who won.
        case showdown([String])
        /// Everyone else folded.
        case won(String)
    }

    public struct Invalid: LocalizedError, Equatable {
        public let reason: String
        public init(_ reason: String) { self.reason = reason }
        public var errorDescription: String? { reason }
    }

    public let setup: Setup
    public private(set) var stage: Stage
    public private(set) var streets = Streets()
    public private(set) var stacks: [String: Double] = [:]
    public private(set) var pot = 0.0
    public private(set) var bets: [String: Double] = [:]
    public private(set) var folded: Set<String> = []

    private var street = 0
    private var queue: [String] = []
    private var lastRaise: Double
    private var currentBet = 0.0
    private var contributed: [String: Double] = [:]

    public var board: [String] { Streets.names.flatMap { streets[$0].board } }
    public var streetName: String { Streets.names[street] }
    private var live: [String] { setup.positions.filter { !folded.contains($0) } }

    public init(_ setup: Setup) throws {
        var setup = setup
        setup.players = min(max(setup.players, 2), 9)
        guard setup.bb > 0, setup.sb >= 0, setup.sb <= setup.bb else { throw Invalid("Check the blinds.") }
        guard setup.stack >= setup.bb else { throw Invalid("Stacks must be at least one big blind.") }
        guard setup.positions.contains(setup.heroPosition) else { throw Invalid("Choose your position.") }
        guard setup.heroCards.count == setup.game.holeCards, Set(setup.heroCards).count == setup.heroCards.count,
              Card.list(setup.heroCards).count == setup.heroCards.count
        else { throw Invalid("Enter your \(setup.game.holeCards) cards, like \(setup.game == .holdem ? "As Kd" : "As Ah Kd Kc").") }
        self.setup = setup
        lastRaise = setup.bb
        let order = setup.positions
        for p in order { stacks[p] = setup.stack }
        stage = .act(order[0])

        // Heads up the button posts the small blind.
        let small = order.count == 2 ? order[0] : order[1]
        let big = order.count == 2 ? order[1] : order[2]
        streets.preflop.actions.append(Action(.sb, player: small, amount: put(small, setup.sb)))
        streets.preflop.actions.append(Action(.bb, player: big, amount: put(big, setup.bb)))
        currentBet = setup.bb
        queue = after(big, includingIt: true)
        advance()
    }

    private mutating func put(_ player: String, _ amount: Double) -> Double {
        let paid = round2(min(amount, stacks[player] ?? 0))
        stacks[player, default: 0] = round2(stacks[player, default: 0] - paid)
        bets[player, default: 0] = round2(bets[player, default: 0] + paid)
        contributed[player, default: 0] = round2(contributed[player, default: 0] + paid)
        pot = round2(pot + paid)
        return paid
    }

    /// Everyone who can still act, in order, starting after a seat. That seat goes last, if asked for.
    private func after(_ player: String, includingIt: Bool = false) -> [String] {
        let order = setup.positions
        let at = order.firstIndex(of: player) ?? 0
        return (1...order.count).map { order[(at + $0) % order.count] }
            .filter { (includingIt || $0 != player) && !folded.contains($0) && stacks[$0, default: 0] > 0 }
    }

    private var actor: String? { if case .act(let who) = stage { who } else { nil } }

    public var toCall: Double {
        guard let actor else { return 0 }
        return round2(min(currentBet - bets[actor, default: 0], stacks[actor, default: 0]))
    }

    /// The smallest and largest street total the player may bet or raise to; nil if they can't.
    public var raiseRange: ClosedRange<Double>? {
        guard let actor else { return nil }
        let all = round2(bets[actor, default: 0] + stacks[actor, default: 0])
        guard all > currentBet else { return nil }
        var most = all
        if setup.game.isOmaha { most = min(most, round2(currentBet + pot + currentBet - bets[actor, default: 0])) }
        let least = round2(currentBet == 0 ? setup.bb : currentBet + lastRaise)
        return min(least, most)...most
    }

    public mutating func apply(_ move: Move) throws {
        if case .board(let cards) = move {
            guard case .board(let due) = stage else { throw Invalid("No board cards are due.") }
            let used = board + setup.heroCards
            guard cards.count == due, Card.list(cards).count == due, Set(used + cards).count == used.count + due
            else { throw Invalid("Enter \(due) different \(due == 1 ? "card" : "cards") that aren't already out.") }
            street += 1
            streets[streetName].board = cards
            bets = [:]; currentBet = 0; lastRaise = setup.bb
            // Postflop the button acts last.
            queue = after(setup.positions[0], includingIt: true)
            advance()
            return
        }
        guard let who = actor else { throw Invalid("Nobody is left to act.") }
        let owed = toCall
        switch move {
        case .fold:
            folded.insert(who)
            streets[streetName].actions.append(Action(.fold, player: who))
            queue.removeAll { $0 == who }
        case .check:
            guard owed <= 0 else { throw Invalid("There is a bet to call.") }
            streets[streetName].actions.append(Action(.check, player: who))
            queue.removeAll { $0 == who }
        case .call:
            guard owed > 0 else { throw Invalid("There is nothing to call.") }
            let paid = put(who, owed)
            streets[streetName].actions.append(Action(.call, player: who, amount: paid, allin: stacks[who] == 0 ? true : nil))
            queue.removeAll { $0 == who }
        case .bet(let wanted):
            guard let range = raiseRange, range.contains(round2(wanted)) else { throw Invalid("That amount isn't allowed.") }
            let to = round2(wanted), over = round2(to - currentBet)
            _ = put(who, to - bets[who, default: 0])
            let allin: Bool? = stacks[who] == 0 ? true : nil
            streets[streetName].actions.append(currentBet == 0
                ? Action(.bet, player: who, amount: to, allin: allin)
                : Action(.raise, player: who, amount: to, by: over, allin: allin))
            lastRaise = max(lastRaise, over)
            currentBet = to
            queue = after(who)
        case .board:
            break
        }
        advance()
    }

    /// Works out what happens next.
    private mutating func advance() {
        if live.count == 1 {
            returnUncalled()
            stage = .won(live[0])
            return
        }
        // Someone with nobody to bet against has nothing to decide.
        let able = live.filter { stacks[$0, default: 0] > 0 }
        if able.count == 1 && bets[able[0], default: 0] >= currentBet { queue = [] }
        if let next = queue.first {
            stage = .act(next)
            return
        }
        returnUncalled()
        let dealt = board.count
        if dealt == 5 { stage = .showdown(live) } else { stage = .board(dealt == 0 ? 3 : 1) }
    }

    /// Gives back the part of the biggest bet nobody matched.
    private mutating func returnUncalled() {
        let sorted = bets.sorted { $0.value > $1.value }
        guard let top = sorted.first else { return }
        let extra = round2(top.value - (sorted.dropFirst().first?.value ?? 0))
        guard extra > 0, !streets[streetName].actions.contains(where: { $0.type == .uncalledReturn }) else { return }
        streets[streetName].actions.append(Action(.uncalledReturn, player: top.key, amount: extra))
        stacks[top.key, default: 0] = round2(stacks[top.key, default: 0] + extra)
        bets[top.key] = round2(top.value - extra)
        contributed[top.key, default: 0] = round2(contributed[top.key, default: 0] - extra)
        pot = round2(pot - extra)
    }

    /// Splits each side pot between the chosen winners who were in it.
    private func shares(_ winners: Set<String>) -> [String: Double] {
        var out: [String: Double] = [:]
        var below = 0.0
        for level in Set(live.map { contributed[$0, default: 0] }).sorted() {
            let size = contributed.values.reduce(0) { $0 + max(0, min($1, level) - below) }
            let inIt = live.filter { contributed[$0, default: 0] >= level }
            let chosen = inIt.filter(winners.contains)
            let takers = chosen.isEmpty ? inIt : chosen
            for p in takers { out[p, default: 0] += size / Double(takers.count) }
            below = level
        }
        // Folded players can have put in more than anyone still in.
        let rest = contributed.values.reduce(0) { $0 + max(0, $1 - below) }
        if rest > 0, let first = out.keys.sorted().first { out[first, default: 0] += rest }
        return out.mapValues(round2)
    }

    /// The finished hand. `shown` holds any opponent cards you saw, by position.
    public func hand(winners: Set<String> = [], shown: [String: [String]] = [:], date: Date = Date()) throws -> Hand {
        let contenders: [String]
        let won: Set<String>
        switch stage {
        case .won(let who): contenders = []; won = [who]
        case .showdown(let all):
            contenders = all; won = winners.intersection(all)
            guard !won.isEmpty else { throw Invalid("Choose who won.") }
        default: throw Invalid("The hand isn't finished.")
        }
        func name(_ position: String) -> String { position == setup.heroPosition ? "Hero" : position }

        var streets = streets
        var seen = Set(setup.heroCards + board)
        for p in contenders {
            let cards = p == setup.heroPosition ? setup.heroCards : shown[p] ?? []
            if cards.isEmpty { continue }
            if p != setup.heroPosition {
                guard cards.count == setup.game.holeCards, Card.list(cards).count == cards.count, seen.isDisjoint(with: cards), Set(cards).count == cards.count
                else { throw Invalid("Check the cards shown by \(p).") }
                seen.formUnion(cards)
            }
            streets[streetName].actions.append(Action(.shows, player: p, cards: cards))
        }
        let takings = shares(won)
        for p in setup.positions where takings[p] != nil {
            streets[streetName].actions.append(Action(.collected, player: p, amount: takings[p]))
        }
        for street in Streets.names {
            streets[street].actions = streets[street].actions.map { a in
                var a = a; a.player = a.player.map(name); return a
            }
        }

        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy/MM/dd HH:mm:ss"
        func plain(_ n: Double) -> String { n == n.rounded() ? String(Int(n)) : String(n) }

        var hand = Hand()
        hand.handId = "M-\(UUID().uuidString)"
        hand.gameType = setup.game
        hand.limitType = setup.game.isOmaha ? .potLimit : .noLimit
        hand.currency = "$"
        hand.sb = setup.sb; hand.bb = setup.bb
        hand.gameLabel = "\(setup.game == .holdem ? "Hold'em" : "PLO") $\(plain(setup.sb))/$\(plain(setup.bb))"
        hand.dateTime = format.string(from: date)
        hand.buttonSeat = 1
        hand.maxSeats = setup.players
        hand.players = setup.positions.enumerated().map {
            Player(seat: $0.offset + 1, name: name($0.element), startStack: setup.stack, isHero: $0.element == setup.heroPosition)
        }
        hand.heroCards = setup.heroCards
        hand.streets = streets
        hand.board = board
        hand.summary.totalPot = pot
        hand.summary.board = board
        hand.summary.results = setup.positions.enumerated().map {
            SeatResult(seat: $0.offset + 1, name: name($0.element),
                       note: contenders.contains($0.element) ? "showed" : "", won: takings[$0.element] != nil)
        }
        hand.showdown = hand.allActions.filter { $0.type == .shows }.map { Shown(player: $0.player ?? "", cards: $0.cards ?? [], description: nil) }
        return hand
    }

    /// "as kd", "AsKd" or "10h 9c" as ["As", "Kd"]; nil if any of it isn't a card.
    public static func cards(_ text: String) -> [String]? {
        let letters = Array(text.replacingOccurrences(of: "10", with: "T").filter { !$0.isWhitespace && $0 != "," })
        guard letters.count % 2 == 0 else { return nil }
        let out = stride(from: 0, to: letters.count, by: 2).map { letters[$0].uppercased() + letters[$0 + 1].lowercased() }
        return out.allSatisfy { Card($0) != nil } ? out : nil
    }
}
