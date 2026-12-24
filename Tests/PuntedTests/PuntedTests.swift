import Foundation
import Testing
@testable import PuntedCore
@testable import PuntedStore

private let fixtures = Bundle.module.resourceURL!.appendingPathComponent("Fixtures")

private func fixtureHands() throws -> [Hand] {
    try HandFiles.read(fixtures).flatMap { Parser.parse($0.text).hands.map(\.hand) }
}

private func cards(_ s: String) -> [Card] { Card.list(s.split(separator: " ").map(String.init)) }

@Test func detectsEveryVariant() {
    #expect(Game.detect(name: "Hold'em", cards: 2) == .holdem)
    #expect(Game.detect(name: "Omaha", cards: 4) == .plo4)
    #expect(Game.detect(name: "PLO-5", cards: 0) == .plo5)
    #expect(Game.detect(name: "PLO", cards: 6) == .plo6)
    #expect(Game.detect(name: "Omaha Hi/Lo", cards: 4) == .plo4hl)
    #expect(Game.detect(name: "5 Card Omaha Hi-Lo", cards: 0) == .plo5hl)
    #expect(Game.detect(name: "ShortDeck", cards: 2) == nil)
}

@Test func readsTournamentOmahaWithNoLimitPostflop() throws {
    let header = "Poker Hand #T1: Tournament #5, Omaholic Bounty $2.50 Omaha (NL postflop) - Level13(400/800(120)) - 2026/07/01 10:00:00"
    let hand = try #require(Parser.parseHand(header))
    #expect(hand.limitType == .potLimitPreflop)
    #expect(hand.gameType == .plo4)
    #expect(hand.gameLabel == "Omaholic Bounty $2.50")
    #expect(hand.limitType.isPotLimit(preflop: true))
    #expect(!hand.limitType.isPotLimit(preflop: false))
}

@Test func omahaUsesExactlyTwoFromHandAndThreeFromBoard() {
    // Four hearts on board and one in hand is not a flush in Omaha.
    let score = Evaluator.omaha(cards("Ah Ks Kd 2c"), cards("Qh Jh 9h 3h 4s"))!.score
    #expect(score.category == .pair)
}

@Test func eightOrBetterLows() {
    let board = cards("3h 4d 8h Ks Qc")
    #expect(Evaluator.low(cards("Ah 2h Kd Kc"), board) == 0b1_0001_1110) // 8-4-3-2-A
    #expect(Evaluator.low(cards("9h 9d Tc Jc"), board) == nil)
    // Only two low cards on board: no low is possible.
    #expect(Evaluator.low(cards("Ah 2h 3d 4c"), cards("5h 6d Ks Qs Jc")) == nil)
    // Counterfeited: the board pairs your ace and deuce.
    #expect(Tags.low(cards("Ah 2h Kd Kc"), cards("As 2s 7d")).contains("nut_low") == false)
}

@Test func parsesFixturesAndKeepsMoneyConsistent() throws {
    let hands = try fixtureHands()
    #expect(hands.contains { $0.gameType == .plo5hl })
    for hand in hands {
        let replay = Replay(hand)
        let end = replay.state(at: replay.count - 1)
        #expect(abs(end.pot - hand.summary.fees) < 0.011, "\(hand.handId)")
        #expect(end.stacks.values.allSatisfy { $0 > -0.011 }, "\(hand.handId)")
    }
}

@Test func sharedHandsRoundTripAndLeakNothing() throws {
    var hands = try fixtureHands()
    // Point this at a real export to run the same checks over your own hands.
    if let real = ProcessInfo.processInfo.environment["PUNTED_REAL"] {
        hands += try HandFiles.read(URL(fileURLWithPath: real)).flatMap { Parser.parse($0.text).hands.map(\.hand) }
    }
    for hand in hands {
        let shared = SharedHand(hand)
        let data = try SharedHand.encode([shared])
        let back = try SharedHand.decode(data)[0].hand()
        #expect(back.heroNet == hand.heroNet)
        var secrets = hand.players.filter { !$0.isHero }.map(\.name) + [hand.handId, hand.dateTime]
        secrets += [hand.tableName, hand.tournamentId].compactMap { $0 }
        let replay = Replay(back)
        let output = String(decoding: data, as: UTF8.self) + replay.text() + replay.aiPrompt() + (try HTMLExport.page(shared))
        // Very short fixture names such as "b1" also occur inside ordinary markup.
        for secret in secrets where secret.count >= 5 {
            #expect(!output.contains(secret), "leaked \(secret)")
        }
    }
}

@Test func rejectsBadSharedFiles() throws {
    var shared = SharedHand(try fixtureHands()[0])
    shared.heroCards = ["Ah", "Ah", "Kd", "Kc"]
    #expect(throws: SharedHand.Invalid.self) { try shared.hand() }
    #expect(throws: SharedHand.Invalid.self) { try SharedHand.decode(Data("nope".utf8)) }
}

@Test func importsFiltersAndKeepsNotes() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("punted-\(UUID().uuidString).sqlite").path
    defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) } }
    let library = try Library(path: path)
    let total = try fixtureHands().count
    #expect(library.importFiles([fixtures]).added == total)
    #expect(library.importFiles([fixtures]).duplicates == total)

    var filter = HandFilter()
    filter.game = .plo5hl
    let row = try #require(library.hands(filter).first)
    filter.flopStrength = ["low", "low_draw"]
    #expect(try library.count(filter) == 1)
    filter.heroCards = "KK"
    #expect(try library.count(filter) == 1)

    try library.setNotes(row.id, "thin value")
    try library.addTag(row.id, "  Review   Later ")
    let found = try library.detail(row.id)
    let detail = try #require(found)
    #expect(detail.notes == "thin value")
    #expect(detail.tags == ["review later"])
    try library.saveView("lows", filter)
    #expect(try library.savedViews().first?.filter == filter)

    let added = try library.addShared(SharedHand(detail.hand, note: "from a friend"))
    #expect(try library.detail(added)?.shared == true)
    #expect(try library.addShared(SharedHand(detail.hand)) == added)
}
