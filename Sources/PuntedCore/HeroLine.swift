/// What the hero did on each street, for filtering and statistics.
public struct HeroLine: Sendable, Equatable {
    /// preflop: fold, check, limp, call, raise, 3bet, 4bet.
    public var preflop: Set<String> = []
    /// flop, turn, river: check, bet, call, raise, fold, check_call, check_raise, check_fold, bet_fold (flop also cbet).
    public var flop: Set<String> = [], turn: Set<String> = [], river: Set<String> = []
    public var sawFlop = false
    /// After the flop, whether you act last among those still able to act. Nil if you never saw a flop.
    public var inPosition: Bool?
    public var vpip = false, pfr = false
    public var threeBet = false, threeBetChance = false
    public var cbet = false, cbetChance = false
    public var wentToShowdown = false, wonShowdown = false
    public var aggressive = 0, calls = 0
    /// For example "R · XC · B": one group per street the hero acted on.
    public var text = ""

    public static let preflopActions = ["fold", "check", "limp", "call", "raise", "3bet", "4bet"]
    public static let postflopActions = ["check", "bet", "call", "raise", "fold", "check_call", "check_raise", "check_fold", "bet_fold",
        "bet_call", "call_check_raise", "fold_check_raise"]

    public init(_ hand: Hand, _ analysis: Analysis) {
        let hero = hand.heroName
        var raises = 0
        var lastRaiser: String?
        var folded = false
        var groups: [String] = []

        var group = ""
        for a in hand.streets.preflop.actions {
            if a.player == hero {
                if raises == 1 && lastRaiser != hero && [.fold, .call, .raise].contains(a.type) { threeBetChance = true }
                switch a.type {
                case .fold: preflop.insert("fold"); folded = true; group += "F"
                case .check: preflop.insert("check"); group += "X"
                case .call:
                    preflop.insert(raises == 0 ? "limp" : "call"); vpip = true
                    group += raises == 0 ? "L" : "C"
                case .raise:
                    let kind = raises == 0 ? "raise" : raises == 1 ? "3bet" : "4bet"
                    preflop.insert(kind); vpip = true; pfr = true
                    if kind == "3bet" { threeBet = true }
                    group += raises == 0 ? "R" : "\(raises + 2)B"
                default: break
                }
            }
            if a.type == .raise { raises += 1; lastRaiser = a.player }
        }
        if !group.isEmpty { groups.append(group) }
        sawFlop = !hand.streets.flop.board.isEmpty && !folded

        if sawFlop {
            // Players who folded, or are all in and so have nothing left to do, don't count.
            let gone = Set(hand.streets.preflop.actions.filter { $0.type == .fold || $0.allin == true }.compactMap(\.player))
            let positions = hand.positions
            // Postflop order: blinds first, the button last.
            let order = ["SB", "BB", "UTG", "UTG+1", "UTG+2", "MP", "MP1", "MP2", "MP3", "LJ", "HJ", "CO", "BTN", "BTN/SB"]
            func rank(_ name: String) -> Int { positions[name].flatMap(order.firstIndex(of:)) ?? -1 }
            let others = hand.players.map(\.name).filter { $0 != hero && !gone.contains($0) }
            if !others.isEmpty && positions[hero] != nil { inPosition = others.allSatisfy { rank($0) < rank(hero) } }
        }

        for name in ["flop", "turn", "river"] {
            var did: Set<String> = []
            var bet = false
            var group = ""
            var checked = false, betted = false
            var checkers: Set<String> = []
            var facingCheckRaise = false
            for a in hand.streets[name].actions {
                if a.player == hero {
                    let first = group.isEmpty
                    if name == "flop" && first && !bet && lastRaiser == hero && [.check, .bet].contains(a.type) {
                        cbetChance = true
                        if a.type == .bet { cbet = true; did.insert("cbet") }
                    }
                    if facingCheckRaise && a.type == .call { did.insert("call_check_raise") }
                    if facingCheckRaise && a.type == .fold { did.insert("fold_check_raise") }
                    facingCheckRaise = false
                    switch a.type {
                    case .check: did.insert("check"); checked = true; group += "X"
                    case .bet: did.insert("bet"); betted = true; aggressive += 1; group += "B"
                    case .call:
                        did.insert("call"); calls += 1; group += "C"
                        if checked { did.insert("check_call") }
                        if betted { did.insert("bet_call") }
                    case .raise:
                        did.insert("raise"); aggressive += 1; group += "R"
                        if checked { did.insert("check_raise") }
                    case .fold:
                        did.insert("fold"); folded = true; group += "F"
                        if checked { did.insert("check_fold") }
                        if betted { did.insert("bet_fold") }
                    default: break
                    }
                }
                if a.type == .bet { bet = true }
                if a.player != hero, let who = a.player {
                    if a.type == .check { checkers.insert(who) }
                    if a.type == .raise && checkers.contains(who) { facingCheckRaise = true }
                }
            }
            if !group.isEmpty { groups.append(group) }
            switch name {
            case "flop": flop = did
            case "turn": turn = did
            default: river = did
            }
        }
        wentToShowdown = sawFlop && !folded && analysis.wentToShowdown
        wonShowdown = wentToShowdown && analysis.heroWon
        text = groups.joined(separator: " · ")
    }
}
