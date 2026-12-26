import PuntedStore

/// How filter values read on screen, and one removable entry for each filter that is on.
enum FilterWords {
    static func label(_ value: String) -> String {
        switch value {
        case "cbet": "C-bet"
        case "3bet": "3-bet"
        case "4bet", "4bet_plus": "4-bet+"
        case "check_call": "Check-call"
        case "check_raise": "Check-raise"
        case "check_fold": "Check-fold"
        case "bet_call": "Bet-call"
        case "bet_fold": "Bet-fold"
        case "call_check_raise": "Call a check-raise"
        case "fold_check_raise": "Fold to a check-raise"
        case "oesd": "Open-ended"
        case "extra_blind": "Straddle or extra blind"
        default: value.count == 1 ? value : value.prefix(1).uppercased() + value.dropFirst().replacingOccurrences(of: "_", with: " ")
        }
    }

    struct Active: Identifiable {
        let id: String
        let label: String
        let clear: (inout HandFilter) -> Void
    }

    static func active(_ f: HandFilter) -> [Active] {
        var out: [Active] = []
        func add(_ id: String, _ label: String, _ clear: @escaping (inout HandFilter) -> Void) { out.append(Active(id: id, label: label, clear: clear)) }
        func set(_ id: String, _ title: String, _ path: WritableKeyPath<HandFilter, Set<String>>) {
            let values = f[keyPath: path]
            if !values.isEmpty { add(id, "\(title): \(values.map(Self.label).sorted().joined(separator: " or "))") { $0[keyPath: path] = [] } }
        }
        func range(_ id: String, _ title: String, _ low: WritableKeyPath<HandFilter, Double?>, _ high: WritableKeyPath<HandFilter, Double?>) {
            let (a, b) = (f[keyPath: low], f[keyPath: high])
            if a == nil && b == nil { return }
            let text = a != nil && b != nil ? "\(a!.formatted())–\(b!.formatted())" : a != nil ? "≥ \(a!.formatted())" : "≤ \(b!.formatted())"
            add(id, "\(title) \(text) bb") { $0[keyPath: low] = nil; $0[keyPath: high] = nil }
        }
        set("pre", "Preflop", \.preflopActions)
        set("flop", "Flop", \.flopActions)
        set("turn", "Turn", \.turnActions)
        set("river", "River", \.riverActions)
        if let ip = f.inPosition { add("ip", ip ? "In position" : "Out of position") { $0.inPosition = nil } }
        set("seats", "Seat", \.seats)
        if let seen = f.sawFlop { add("street", seen ? "Postflop only" : "Preflop only") { $0.sawFlop = nil } }
        set("extras", "Extra", \.extras)
        set("tags", "Tag", \.tags)
        if f.starredOnly { add("starred", "Favorites") { $0.starredOnly = false } }
        if f.sharedOnly { add("shared", "Shared with me") { $0.sharedOnly = false } }
        if !f.heroCards.isEmpty { add("cards", "Cards \(f.heroCards.uppercased())") { $0.heroCards = "" } }
        set("suited", "Suitedness", \.suitedness)
        set("shape", "Shape", \.shapes)
        set("players", "Players", \.flopTypes)
        set("texture", "Flop suits", \.textures)
        set("high", "Flop high", \.highCards)
        set("flopHand", "Flop hand", \.flopStrength)
        set("turnHand", "Turn hand", \.turnStrength)
        set("riverHand", "River hand", \.riverStrength)
        if let won = f.heroWon { add("won", won ? "Won" : "Lost") { $0.heroWon = nil } }
        if let showdown = f.showdown { add("showdown", showdown ? "Went to showdown" : "No showdown") { $0.showdown = nil } }
        set("pot", "Pot", \.potTypes)
        range("potSize", "Pot", \.potMin, \.potMax)
        range("stack", "Stack", \.stackMin, \.stackMax)
        if let format = f.format { add("format", label(format)) { $0.format = nil } }
        if let days = f.withinDays { add("days", days == 1 ? "Last 24 hours" : "Last \(days) days") { $0.withinDays = nil } }
        return out
    }
}
