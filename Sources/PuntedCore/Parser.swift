import Foundation

private struct Regex_: @unchecked Sendable {
    let re: NSRegularExpression
    init(_ pattern: String) {
        // {M} is a chip or cash amount such as "1,200" or "$0.25".
        let full = pattern.replacingOccurrences(of: "{M}", with: "[$¥€£]?([\\d,]+(?:\\.\\d+)?)")
        re = try! NSRegularExpression(pattern: full)
    }
    func match(_ s: String) -> [String?]? {
        let range = NSRange(s.startIndex..., in: s)
        guard let m = re.firstMatch(in: s, range: range) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } }
    }
    func all(_ s: String) -> [String] {
        re.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap {
            Range($0.range(at: 1), in: s).map { String(s[$0]) }
        }
    }
}

public struct ParseResult: Sendable {
    public var hands: [(hand: Hand, raw: String)] = []
    /// Header lines of hands we could not read. Reported, never silently dropped.
    public var unrecognized: [String] = []
}

public enum Parser {
    private static let header = Regex_(
        "^Poker Hand #(\\S+): (?:Tournament #(\\S+), (.+?) )?" +
        "(Hold'em|ShortDeck|Short Deck|[456][ -]Card Omaha(?: Hi[/-]Lo)?|Omaha(?:[ -][456])?(?: Hi[/-]Lo)?|PLO(?:-?[456])?(?: Hi[/-]Lo)?)" +
        "(?: \\((NL postflop)\\))?(?: (No Limit|Pot Limit|Fixed Limit|Limit))? " +
        "(?:- Level\\s?(\\d+) ?)?\\(([$¥€£]?)([\\d,.]+)/{M}(?:\\s?\\({M}\\))?[^)]*\\) - (\\d{4}/\\d\\d/\\d\\d \\d\\d?:\\d\\d:\\d\\d)")
    private static let table = Regex_("^Table '(.+)' (\\d+)-max Seat #(\\d+) is the button")
    private static let seat = Regex_("^Seat (\\d+): (\\S+) \\({M} in chips")
    private static let ante = Regex_("^(\\S+): posts the ante {M}")
    private static let smallBlind = Regex_("^(\\S+): posts small blind {M}")
    private static let bigBlind = Regex_("^(\\S+): posts big blind {M}")
    private static let straddle = Regex_("^(\\S+): (?:posts )?straddles? {M}")
    private static let deadBlind = Regex_("^(\\S+): posts (?:missed|dead) blind {M}")
    private static let cashDrop = Regex_("^Cash Drop to Pot : total {M}")
    private static let dealt = Regex_("^Dealt to (\\S+)(?: \\[(.+)\\])?")
    private static let call = Regex_("^(\\S+): calls {M}( and is all-in)?")
    private static let bet = Regex_("^(\\S+): bets {M}( and is all-in)?")
    private static let raise = Regex_("^(\\S+): raises {M} to {M}( and is all-in)?")
    private static let shows = Regex_("^(\\S+): shows \\[([^\\]]+)\\](?: \\((.+)\\))?")
    private static let cashoutGot = Regex_("^(\\S+): Receives Cashout \\({M}\\)")
    private static let cashoutCost = Regex_("^(\\S+): Pays Cashout Risk \\({M}\\)")
    private static let uncalled = Regex_("^Uncalled bet \\({M}\\) returned to (\\S+)")
    private static let collected = Regex_("^(\\S+) collected {M} from pot")
    private static let streetLine = Regex_("^\\*\\*\\* (?:(FIRST|SECOND|THIRD) )?(FLOP|TURN|RIVER) \\*\\*\\*\\s*(?:\\[(.+?)\\])?\\s*(?:\\[(.+?)\\])?")
    private static let showdownLine = Regex_("^\\*\\*\\* (?:(?:FIRST|SECOND|THIRD) )?SHOW ?DOWN \\*\\*\\*")
    private static let totalPot = Regex_("^Total pot {M} \\| Rake {M}")
    private static let fees = Regex_("(?:Jackpot|Bingo|Fortune|Tax) [$¥€£]?([\\d,]+(?:\\.\\d+)?)")
    private static let boardLine = Regex_("^(?:FIRST )?Board \\[(.+)\\]")
    private static let summarySeat = Regex_("^Seat (\\d+): (\\S+)(.*)")
    private static let won = Regex_("\\bwon\\b|collected")

    static func number(_ s: String?) -> Double { Double((s ?? "").replacingOccurrences(of: ",", with: "")) ?? 0 }

    static func cards(_ s: String?) -> [String] {
        (s ?? "").split(separator: " ").map(String.init).filter { Card($0) != nil }
    }

    public static func split(_ text: String) -> [String] {
        var text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        var blocks: [String] = []
        var current: [Substring] = []
        func flush() {
            let block = current.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if block.hasPrefix("Poker Hand #") { blocks.append(block) }
            current = []
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("Poker Hand #") { flush() }
            current.append(line)
        }
        flush()
        return blocks
    }

    public static func parse(_ text: String) -> ParseResult {
        var result = ParseResult()
        for block in split(text) {
            if let hand = parseHand(block) { result.hands.append((hand, block)) }
            else { result.unrecognized.append(String(block.prefix { $0 != "\n" })) }
        }
        return result
    }

    public static func parseHand(_ block: String) -> Hand? {
        let lines = block.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = lines.first, let h = header.match(first) else { return nil }

        let heroLine = lines.first { $0.hasPrefix("Dealt to Hero [") }
        var cardCount = cards(heroLine.flatMap { dealt.match($0)?[2] }).count
        if cardCount == 0 {
            cardCount = lines.compactMap { shows.match($0).map { cards($0[2]).count } }.max() ?? 0
        }
        guard let game = Game.detect(name: h[4]!, cards: cardCount) else { return nil }

        var hand = Hand()
        hand.handId = h[1]!
        hand.tournamentId = h[2]
        hand.gameType = game
        switch h[6] {
        case "No Limit": hand.limitType = .noLimit
        case "Pot Limit": hand.limitType = .potLimit
        case .some: hand.limitType = .fixedLimit
        case nil: hand.limitType = game.isOmaha ? .potLimit : .noLimit
        }
        if h[5] != nil { hand.limitType = .potLimitPreflop }
        hand.format = h[2] == nil ? "cash" : "tournament"
        let currency = h[8] ?? ""
        hand.currency = currency.isEmpty ? nil : currency
        hand.gameLabel = h[3]?.trimmingCharacters(in: .whitespaces)
            ?? "\(game == .holdem ? "Hold'em" : game == .plo4 ? "PLO" : game.label) \(currency)\(h[9]!)/\(currency)\(h[10]!)"
        hand.level = h[7].flatMap(Int.init)
        hand.sb = number(h[9])
        hand.bb = number(h[10])
        hand.ante = number(h[11])
        hand.dateTime = h[12]!

        var phase = "header"
        var street = "preflop"
        func add(_ action: Action, to name: String? = nil) { hand.streets[name ?? street].actions.append(action) }

        for line in lines.dropFirst() {
            if line.hasPrefix("Table "), let m = table.match(line) {
                hand.tableName = m[1]; hand.maxSeats = Int(m[2]!); hand.buttonSeat = Int(m[3]!)
                continue
            }
            if phase == "header", line.hasPrefix("Seat "), let m = seat.match(line) {
                hand.players.append(Player(seat: Int(m[1]!) ?? 0, name: m[2]!, startStack: number(m[3]), isHero: m[2] == "Hero"))
                continue
            }
            if line == "*** HOLE CARDS ***" { phase = "preflop"; street = "preflop"; continue }
            if line.hasPrefix("Dealt to "), let m = dealt.match(line) {
                if m[1] == "Hero", m[2] != nil { hand.heroCards = cards(m[2]) }
                continue
            }
            if line.hasPrefix("***") {
                if let m = streetLine.match(line) {
                    let name = m[2]!.lowercased()
                    if m[1] == "SECOND" || m[1] == "THIRD" {
                        // Extra run-outs are kept for the replay; stats and tags use run 1.
                        add(Action(.runout, cards: cards(m[3]) + cards(m[4]),
                                   description: "\(m[1] == "SECOND" ? "Run 2" : "Run 3") \(name)"))
                        continue
                    }
                    street = name; phase = name
                    let dealtCards = cards(name == "flop" ? m[3] : m[4])
                    hand.streets[name].board = dealtCards
                    hand.board += dealtCards
                } else if showdownLine.match(line) != nil {
                    phase = "showdown"
                } else if line == "*** SUMMARY ***" {
                    phase = "summary"
                }
                continue
            }

            if phase == "summary" {
                if line.hasPrefix("Total pot"), let m = totalPot.match(line) {
                    hand.summary.totalPot = number(m[1])
                    hand.summary.rake = number(m[2])
                    hand.summary.fees = round2(hand.summary.rake + fees.all(line).reduce(0) { $0 + number($1) })
                } else if let m = boardLine.match(line) {
                    hand.summary.board = cards(m[1])
                } else if let m = summarySeat.match(line) {
                    let note = m[3]!.trimmingCharacters(in: .whitespaces)
                    hand.summary.results.append(SeatResult(seat: Int(m[1]!) ?? 0, name: m[2]!, note: note, won: won.match(m[3]!) != nil))
                }
                continue
            }

            if line.contains(": posts ") || line.contains("straddle") {
                if let m = ante.match(line) { add(Action(.ante, player: m[1], amount: number(m[2])), to: "preflop") }
                else if let m = smallBlind.match(line) { add(Action(.sb, player: m[1], amount: number(m[2])), to: "preflop") }
                else if let m = bigBlind.match(line) { add(Action(.bb, player: m[1], amount: number(m[2])), to: "preflop") }
                else if let m = straddle.match(line) { add(Action(.straddle, player: m[1], amount: number(m[2])), to: "preflop") }
                else if let m = deadBlind.match(line) { add(Action(.deadBlind, player: m[1], amount: number(m[2])), to: "preflop") }
                continue
            }
            if let colon = line.range(of: ": ") {
                let who = String(line[..<colon.lowerBound])
                let verb = line[colon.upperBound...]
                if verb.hasPrefix("folds") { add(Action(.fold, player: who)) }
                else if verb.hasPrefix("checks") { add(Action(.check, player: who)) }
                else if let m = call.match(line) { add(Action(.call, player: m[1], amount: number(m[2]), allin: m[3] != nil)) }
                else if let m = bet.match(line) { add(Action(.bet, player: m[1], amount: number(m[2]), allin: m[3] != nil)) }
                else if let m = raise.match(line) {
                    add(Action(.raise, player: m[1], amount: number(m[3]), by: number(m[2]), allin: m[4] != nil))
                } else if let m = shows.match(line) {
                    let entry = Shown(player: m[1]!, cards: cards(m[2]), description: m[3])
                    add(Action(.shows, player: entry.player, cards: entry.cards, description: entry.description))
                    hand.showdown.append(entry)
                } else if let m = cashoutGot.match(line) { add(Action(.cashoutReceived, player: m[1], amount: number(m[2]))) }
                else if let m = cashoutCost.match(line) { add(Action(.cashoutPaid, player: m[1], amount: number(m[2]))) }
                else if let m = cashDrop.match(line) { add(Action(.cashDrop, amount: number(m[1]))) }
                continue
            }
            if let m = uncalled.match(line) { add(Action(.uncalledReturn, player: m[2], amount: number(m[1]))) }
            else if let m = collected.match(line) { add(Action(.collected, player: m[1], amount: number(m[2]))) }
        }
        return hand
    }
}
