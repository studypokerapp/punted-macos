/// Money put in the pot on top of the two blinds.
public enum Extra {
    public static let all = ["cash_drop", "bomb_pot", "extra_blind"]

    public static func of(_ hand: Hand) -> Set<String> {
        var out: Set<String> = []
        let actions = hand.streets.preflop.actions
        if actions.contains(where: { $0.type == .cashDrop }) { out.insert("cash_drop") }
        // A straddle, a missed blind, or a second big blind from someone sitting in.
        if actions.contains(where: { $0.type == .straddle || $0.type == .deadBlind })
            || actions.filter({ $0.type == .bb }).count > 1 { out.insert("extra_blind") }
        // Everyone antes and the hand goes straight to the flop, with nobody acting before it.
        let voluntary: Set<ActionType> = [.fold, .check, .call, .bet, .raise]
        if actions.filter({ $0.type == .ante }).count > 1, !hand.streets.flop.board.isEmpty,
           !actions.contains(where: { voluntary.contains($0.type) || $0.type == .sb || $0.type == .bb }) {
            out.insert("bomb_pot")
        }
        return out
    }
}
