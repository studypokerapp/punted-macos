import Foundation

public extension Replay {
    func name(_ player: String) -> String {
        guard let position = positions[player], position != player else { return player }
        return "\(player) (\(position))"
    }

    func describe(_ step: Step, _ amounts: Amounts) -> String {
        switch step.kind {
        case .start: return "Hand starts"
        case .street(let street, let cards): return "— \(street.uppercased()): \(cards.joined(separator: " ")) —"
        case .action(let a):
            let amount = amounts.text(a.amount ?? 0)
            let pct = step.percent.map { " (b\($0))" } ?? ""
            let allin = a.allin == true ? " and is all-in" : ""
            if a.type == .cashDrop { return "Cash drop adds \(amount) to the pot" }
            if a.type == .runout { return "\(a.description ?? "Run out"): \((a.cards ?? []).joined(separator: " "))" }
            let who = name(a.player ?? "")
            switch a.type {
            case .sb: return "\(who) posts small blind \(amount)"
            case .bb: return "\(who) posts big blind \(amount)"
            case .straddle: return "\(who) straddles \(amount)"
            case .fold: return "\(who) folds"
            case .check: return "\(who) checks"
            case .call: return "\(who) calls \(amount)\(allin)"
            case .bet: return "\(who) bets \(amount)\(pct)\(allin)"
            case .raise: return "\(who) raises to \(amount)\(pct)\(allin)"
            case .shows: return "\(who) shows \((a.cards ?? []).joined(separator: " "))\(a.description.map { " (\($0))" } ?? "")"
            case .uncalledReturn: return "Uncalled bet \(amount) returned to \(who)"
            case .collected: return "\(who) collects \(amount)"
            case .cashoutReceived: return "\(who) takes an EV cashout of \(amount)"
            default: return "\(who): \(a.type.rawValue)"
            }
        }
    }

    /// The hand as plain text for chats and forums.
    func text(inBB: Bool = true) -> String {
        let amounts = Amounts(hand, inBB: inBB)
        var lines = ["\(hand.gameType.label) · \(hand.format == "cash" ? "cash" : "tournament") · \(hand.players.count) players"]
        lines.append(hand.players.map { "\(name($0.name)) \(amounts.text($0.startStack))" }.joined(separator: ", "))
        if let cards = hand.heroCards { lines.append("Hero holds \(cards.joined(separator: " "))") }
        lines.append("")
        lines += steps.dropFirst().map { describe($0, amounts) }
        return lines.joined(separator: "\n")
    }

    func aiPrompt() -> String {
        "Analyze this \(hand.gameType.label) \(hand.format == "cash" ? "cash game" : "tournament") poker hand. I am Hero.\n" +
        "Give feedback on my preflop, flop, turn, and river decisions.\n\n" + text()
    }
}
