import Foundation

/// The only shape a hand ever takes when it leaves this Mac. It is built field by
/// field, so opponents' IDs, the hand ID, table, tournament, date and your tags
/// can't slip through. Players are known by their position.
public struct SharedHand: Codable, Sendable, Equatable {
    public struct Seat: Codable, Sendable, Equatable {
        public var seat: Int
        public var name: String
        public var stack: Double
        public var hero: Bool
        public var showed: Bool
        public var won: Bool
    }

    public var id: String
    public var game: Game
    public var limit: LimitType
    public var format: String
    public var currency: String?
    public var sb: Double
    public var bb: Double
    public var ante: Double
    public var button: Int?
    public var seats: [Seat]
    public var heroCards: [String]?
    public var streets: Streets
    public var pot: Double
    public var rake: Double
    public var note: String?

    public struct Invalid: LocalizedError {
        public let reason: String
        public init(reason: String) { self.reason = reason }
        public var errorDescription: String? { "This isn't a hand Punted can open: \(reason)." }
    }

    public init(_ hand: Hand, note: String? = nil) {
        let positions = hand.positions
        // Everyone gets a unique label; hero keeps "Hero".
        var alias: [String: String] = [:]
        for player in hand.players.sorted(by: { $0.seat < $1.seat }) {
            var name = player.name == hand.heroName ? "Hero" : positions[player.name] ?? "Seat\(player.seat)"
            name = name.replacingOccurrences(of: "/", with: "-")
            while alias.values.contains(name) { name += "'" }
            alias[player.name] = name
        }
        func anonymise(_ a: Action) -> Action {
            var a = a
            a.player = a.player.map { alias[$0] ?? "Player" }
            return a
        }
        var streets = hand.streets
        for street in Streets.names { streets[street].actions = streets[street].actions.map(anonymise) }

        game = hand.gameType
        limit = hand.limitType
        format = hand.format
        currency = hand.currency
        sb = hand.sb; bb = hand.bb; ante = hand.ante
        button = hand.buttonSeat
        seats = hand.players.map { p in
            let result = hand.summary.results.first { $0.name == p.name }
            return Seat(seat: p.seat, name: alias[p.name]!, stack: p.startStack, hero: p.isHero,
                        showed: result?.note.contains("showed") ?? false, won: result?.won ?? false)
        }
        heroCards = hand.heroCards
        self.streets = streets
        pot = hand.summary.totalPot
        rake = hand.summary.fees
        self.note = note.flatMap { $0.isEmpty ? nil : $0 }
        id = ""
        id = fingerprint()
    }

    /// Identifies the same shared hand twice, without carrying GGPoker's hand ID.
    private func fingerprint() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var copy = self
        copy.id = ""; copy.note = nil
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in (try? encoder.encode(copy)) ?? Data() { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return "S" + String(hash, radix: 16)
    }

    /// Back to a replayable hand. Files come from other people, so check them.
    public func hand() throws -> Hand {
        func require(_ ok: Bool, _ reason: String) throws { if !ok { throw Invalid(reason: reason) } }
        try require((2...10).contains(seats.count), "bad number of players")
        try require(Set(seats.map(\.name)).count == seats.count, "players aren't unique")
        try require(seats.filter(\.hero).count <= 1, "more than one hero")
        // built in steps with the type given: older compilers give up on the one-line sum
        var amounts: [Double] = [sb, bb, ante, pot, rake]
        amounts += seats.map(\.stack)
        for action in Streets.names.flatMap({ streets[$0].actions }) {
            amounts.append(Double(action.amount ?? 0))
            amounts.append(Double(action.by ?? 0))
        }
        try require(amounts.allSatisfy { $0.isFinite && $0 >= 0 && $0 < 1e12 }, "bad amounts")
        try require(bb > 0, "no big blind")
        let actions = Streets.names.flatMap { streets[$0].actions }
        try require(actions.count <= 500, "too many actions")
        let board = Streets.names.flatMap { streets[$0].board }
        let dealt = (heroCards ?? []) + board
        try require(board.count <= 5 && (heroCards?.count ?? 0) <= 6, "too many cards")
        try require(Card.list(dealt).count == dealt.count && Set(dealt).count == dealt.count, "bad cards")
        for a in actions {
            try require((a.cards ?? []).count <= 6 && Card.list(a.cards ?? []).count == (a.cards ?? []).count, "bad cards")
            try require((a.player?.count ?? 0) <= 40 && (a.description?.count ?? 0) <= 120, "text too long")
        }
        try require(seats.allSatisfy { $0.name.count <= 40 } && (note?.count ?? 0) <= 5000 && id.count <= 40, "text too long")

        var hand = Hand()
        hand.handId = id
        hand.gameType = game
        hand.limitType = limit
        hand.format = format == "tournament" ? "tournament" : "cash"
        hand.currency = currency.map { String($0.prefix(1)) }
        hand.sb = sb; hand.bb = bb; hand.ante = ante
        hand.buttonSeat = button
        hand.gameLabel = "Shared \(game.label)"
        hand.players = seats.map { Player(seat: $0.seat, name: $0.name, startStack: $0.stack, isHero: $0.hero) }
        hand.heroName = seats.first(where: \.hero)?.name ?? "Hero"
        hand.heroCards = heroCards
        hand.streets = streets
        hand.board = board
        hand.summary.totalPot = pot
        hand.summary.fees = rake
        hand.summary.results = seats.map {
            SeatResult(seat: $0.seat, name: $0.name, note: $0.showed ? "showed" : "", won: $0.won)
        }
        hand.showdown = actions.filter { $0.type == .shows }.map { Shown(player: $0.player ?? "", cards: $0.cards ?? [], description: $0.description) }
        return hand
    }

    // MARK: - .punted files

    private struct File: Codable {
        var punted = 1
        var hands: [SharedHand]
    }

    public static func encode(_ hands: [SharedHand]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(File(hands: hands))
    }

    public static func decode(_ data: Data) throws -> [SharedHand] {
        guard data.count <= 5 << 20 else { throw Invalid(reason: "the file is too large") }
        let file: File
        do { file = try JSONDecoder().decode(File.self, from: data) }
        catch { throw Invalid(reason: "the file is damaged or not a Punted file") }
        guard file.punted == 1 else { throw Invalid(reason: "it was made by a newer version") }
        guard (1...500).contains(file.hands.count) else { throw Invalid(reason: "bad number of hands") }
        return file.hands
    }
}
