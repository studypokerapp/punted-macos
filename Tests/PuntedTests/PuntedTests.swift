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

private func play(_ preflop: [Action], _ flop: [Action] = []) -> HeroLine {
    var hand = Hand()
    hand.streets.preflop.actions = preflop
    hand.streets.flop.actions = flop
    if !flop.isEmpty { hand.streets.flop.board = ["2c", "7d", "9h"] }
    return HeroLine(hand, Analyzer.analyze(hand))
}

@Test func readsTheHeroLine() {
    let bettor = play([Action(.raise, player: "Hero", amount: 3), Action(.call, player: "a", amount: 3)],
                      [Action(.check, player: "a"), Action(.bet, player: "Hero", amount: 4), Action(.raise, player: "a", amount: 12),
                       Action(.fold, player: "Hero")])
    #expect(bettor.preflop == ["raise"] && bettor.pfr && bettor.vpip && bettor.sawFlop)
    #expect(bettor.cbet && bettor.cbetChance)
    #expect(bettor.flop == ["cbet", "bet", "fold", "bet_fold", "fold_check_raise"])
    #expect(bettor.text == "R · BF")

    let caller = play([Action(.raise, player: "a", amount: 3), Action(.call, player: "Hero", amount: 3)],
                      [Action(.check, player: "Hero"), Action(.bet, player: "a", amount: 4), Action(.raise, player: "Hero", amount: 12)])
    #expect(caller.threeBetChance && !caller.threeBet && !caller.cbetChance)
    #expect(caller.flop.contains("check_raise"))

    let threeBettor = play([Action(.raise, player: "a", amount: 3), Action(.raise, player: "Hero", amount: 9), Action(.fold, player: "a")])
    #expect(threeBettor.threeBet && threeBettor.preflop == ["3bet"] && !threeBettor.sawFlop)
}

@Test func filtersByActionAndCountsStatistics() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("punted-\(UUID().uuidString).sqlite").path
    defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) } }
    let library = try Library(path: path)
    _ = library.importFiles([fixtures])
    let hands = try fixtureHands()
    let lines = hands.map { HeroLine($0, Analyzer.analyze($0)) }

    var filter = HandFilter()
    filter.sawFlop = true
    #expect(try library.count(filter) == lines.filter(\.sawFlop).count)
    filter.sawFlop = false
    #expect(try library.count(filter) == lines.filter { !$0.sawFlop }.count)
    filter.sawFlop = nil
    filter.preflopActions = ["raise", "3bet"]
    #expect(try library.count(filter) == lines.filter { !$0.preflop.isDisjoint(with: ["raise", "3bet"]) }.count)

    let stats = try library.statistics(HandFilter())
    #expect(stats.total.hands == hands.count)
    #expect(stats.positions.map(\.hands).reduce(0, +) == hands.count)
    #expect(Int(stats.total.vpip) == lines.filter(\.vpip).count)
    #expect(stats.curve.count == hands.count)

    // Reopening with out-of-date analysis rebuilds it and keeps your marks.
    let row = try #require(library.hands(HandFilter()).first)
    try library.addTag(row.id, "keep")
    let raw = try SQLite(path: path)
    try raw.exec("UPDATE hand SET analyzer_version = 1, vpip = 0, line = ''; DELETE FROM hand_label")
    let reopened = try Library(path: path)
    #expect(try reopened.statistics(HandFilter()).total.vpip == stats.total.vpip)
    #expect(try reopened.detail(row.id)?.tags == ["keep"])
}

@Test func readsSavedViewsFromOlderVersions() throws {
    let old = #"{"heroCards":"AA","sort":"played_at","ascending":false,"starredOnly":false,"sharedOnly":false,"tags":[]}"#
    let filter = try JSONDecoder().decode(HandFilter.self, from: Data(old.utf8))
    #expect(filter.heroCards == "AA" && filter.sawFlop == nil && filter.flopActions.isEmpty)
}

@Test func readsCheckRaisesAndPosition() {
    var hand = Hand()
    hand.players = [Player(seat: 1, name: "Hero", startStack: 100, isHero: true), Player(seat: 2, name: "s", startStack: 100, isHero: false),
                    Player(seat: 3, name: "b", startStack: 100, isHero: false)]
    hand.streets.preflop.actions = [Action(.sb, player: "s", amount: 0.5), Action(.bb, player: "b", amount: 1),
                                    Action(.raise, player: "Hero", amount: 3), Action(.fold, player: "s"), Action(.call, player: "b", amount: 2)]
    hand.streets.flop.board = ["2c", "7d", "9h"]
    hand.streets.flop.actions = [Action(.check, player: "b"), Action(.bet, player: "Hero", amount: 4),
                                 Action(.raise, player: "b", amount: 12), Action(.call, player: "Hero", amount: 8)]
    let line = HeroLine(hand, Analyzer.analyze(hand))
    #expect(line.inPosition == true) // Hero is on the button.
    #expect(line.flop.isSuperset(of: ["bet_call", "call_check_raise"]) && !line.flop.contains("fold_check_raise"))

    hand.heroName = "b"
    #expect(HeroLine(hand, Analyzer.analyze(hand)).inPosition == false)
}

@Test func filtersByPositionAndManagesTags() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("punted-\(UUID().uuidString).sqlite").path
    defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) } }
    let library = try Library(path: path)
    _ = library.importFiles([fixtures])
    let lines = try fixtureHands().map { HeroLine($0, Analyzer.analyze($0)) }
    var filter = HandFilter()
    for value in [true, false] {
        filter.inPosition = value
        #expect(try library.count(filter) == lines.filter { $0.inPosition == value }.count)
    }
    let stats = try library.statistics(HandFilter()).total
    #expect(stats.won + stats.lost <= stats.hands && stats.lostBB <= 0 && stats.wonBB >= 0)

    let rows = try library.hands(HandFilter())
    try library.addTag(rows[0].id, "a"); try library.addTag(rows[1].id, "b")
    try library.renameTag("a", to: "b")
    #expect(try library.tagCounts().map(\.tag) == ["b"])
    #expect(try library.tagCounts()[0].games.values.reduce(0, +) == 2)
    try library.deleteTag("b")
    #expect(try library.allTags().isEmpty)
}

@Test func tagsHaveColours() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("punted-\(UUID().uuidString).sqlite").path
    defer { try? FileManager.default.removeItem(atPath: path) }
    do {
        let library = try Library(path: path)
        #expect(library.importFiles([fixtures]).added > 0)
        let id = try library.hands(HandFilter())[0].id
        try library.createTag("picked", color: 5)
        try library.createTag("in turn")
        try library.addTag(id, "from a hand")
        #expect(try library.tagColors() == ["picked": 5, "in turn": 1, "from a hand": 2])
        try library.createTag("picked", color: 0) // you have it already
        try library.setTagColor("in turn", 7)
        try library.renameTag("picked", to: "renamed")
        try library.renameTag("from a hand", to: "in turn") // merged into, so its colour stays
        #expect(try library.tagColors() == ["renamed": 5, "in turn": 7])
    }
    // Colours are kept when the library is opened again.
    #expect(try Library(path: path).tagColors() == ["renamed": 5, "in turn": 7])
}

@Test func switchingGameDropsImpossibleFilters() {
    var filter = HandFilter()
    filter.game = .holdem
    filter.shapes = ["aces"]
    filter.suitedness = ["double_suited"]
    filter.flopStrength = ["wrap", "set", "low"]
    filter.riverStrength = ["gutshot", "flush"]
    let fitted = filter.adapted()
    #expect(fitted.shapes.isEmpty && fitted.suitedness.isEmpty)
    #expect(fitted.flopStrength == ["set"] && fitted.riverStrength == ["flush"])
    #expect(fitted.activeCount == 2)
}

@Test func noChipsStayOutOnceTheyAreReturnedOrPaid() throws {
    for hand in try fixtureHands() {
        let replay = Replay(hand)
        #expect(replay.state(at: replay.count - 1).bets.values.allSatisfy { $0 > 0 }, "\(hand.handId)")
        if hand.allActions.contains(where: { $0.type == .collected }) {
            #expect(replay.state(at: replay.count - 1).bets.isEmpty, "\(hand.handId)")
        }
    }
}

@Test func preflopOnlyDropsPostflopChoicesAndReadsOldViews() throws {
    var filter = HandFilter()
    filter.flopActions = ["bet"]; filter.inPosition = true; filter.preflopActions = ["fold"]
    filter.sawFlop = false
    let fitted = filter.adapted()
    #expect(fitted.flopActions.isEmpty && fitted.inPosition == nil && fitted.preflopActions == ["fold"])
    let old = try JSONDecoder().decode(HandFilter.self, from: Data(#"{"postflopOnly":true}"#.utf8))
    #expect(old.sawFlop == true)
}

@Test func tagsAtImportAndActsOnManyHands() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("punted-\(UUID().uuidString).sqlite").path
    defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) } }
    let library = try Library(path: path)
    let first = library.importFiles([fixtures], tags: ["  Friday   Game ", "live", "live", " "])
    #expect(first.tags == ["friday game", "live"] && first.tagged == first.added && first.added > 1)
    #expect(Library.countHands([fixtures]) >= first.added)
    // Importing again adds nothing but still tags what is there.
    let again = library.importFiles([fixtures], tags: ["review"])
    #expect(again.added == 0 && again.tagged == first.added)

    let ids = Set(try library.hands(HandFilter()).map(\.id))
    try library.setStarred(ids, true)
    var favorites = HandFilter(); favorites.starredOnly = true
    #expect(try library.count(favorites) == ids.count)
    try library.addTag(ids, "bulk")
    #expect(try library.tagCounts().first { $0.tag == "bulk" }?.games.values.reduce(0, +) == ids.count)
    let gone = try #require(ids.first)
    try library.delete([gone])
    #expect(try library.count() == ids.count - 1)
    #expect(try library.detail(gone) == nil)
    let raw = try SQLite(path: path)
    for table in ["hand_text", "hand_label", "hand_tag"] {
        #expect(try raw.run("SELECT 1 FROM \(table) WHERE hand = ?", [gone]).isEmpty)
    }
}

@Test func buildsAndStoresAHandTypedIn() throws {
    var setup = HandBuilder.Setup()
    setup.players = 3; setup.heroPosition = "BB"; setup.heroCards = try #require(HandBuilder.cards("as ad"))
    #expect(HandBuilder.cards("10h9c") == ["Th", "9c"] && HandBuilder.cards("zz") == nil)
    var b = try HandBuilder(setup)
    #expect(b.stage == .act("BTN") && b.pot == 1.5 && b.toCall == 1)
    try b.apply(.bet(3))
    try b.apply(.fold)
    #expect(b.stage == .act("BB") && b.toCall == 2)
    try b.apply(.call)
    #expect(b.stage == .board(3))
    #expect(throws: HandBuilder.Invalid.self) { try b.apply(.board(["As", "2c", "3c"])) }
    try b.apply(.board(["2c", "7d", "9h"]))
    try b.apply(.check)
    try b.apply(.bet(4))
    try b.apply(.bet(12))
    try b.apply(.call)
    try b.apply(.board(["Qs"]))
    try b.apply(.bet(85))
    try b.apply(.call)
    #expect(b.stage == .board(1))
    try b.apply(.board(["3d"]))
    #expect(b.stage == .showdown(["BTN", "BB"]) && b.pot == 200.5)
    let hand = try b.hand(winners: ["BB"], shown: ["BTN": ["Kc", "Kh"]])
    #expect(hand.heroNet == 100.5)
    #expect(hand.positions["Hero"] == "BB")

    // Winning without a showdown gets the uncalled bet back.
    var folded = try HandBuilder(setup)
    try folded.apply(.bet(3)); try folded.apply(.fold); try folded.apply(.fold)
    #expect(folded.stage == .won("BTN") && folded.pot == 2.5)
    #expect(try folded.hand().heroNet == -1)

    let path = FileManager.default.temporaryDirectory.appendingPathComponent("punted-\(UUID().uuidString).sqlite").path
    defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) } }
    let library = try Library(path: path)
    let id = try library.addManual(hand)
    let row = try #require(library.hands(HandFilter()).first)
    #expect(row.id == id && row.players == "heads_up" && row.netBB == 100.5 && row.line.contains("XR"))
    #expect(try library.detail(id)?.hand == hand)
}

@Test func keepsPotLimitInOmaha() throws {
    var setup = HandBuilder.Setup()
    setup.game = .plo4; setup.players = 2; setup.heroCards = ["As", "Ah", "Kd", "Kc"]
    let b = try HandBuilder(setup)
    #expect(b.stage == .act("BTN") && b.raiseRange == 2...3)
}

@Test func keepsTagsThatNoHandHas() throws {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("punted-\(UUID().uuidString).sqlite").path
    defer { for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) } }
    let library = try Library(path: path)
    try library.createTag("Bluff  Catch")
    #expect(try library.tagCounts().map(\.tag) == ["bluff catch"] && library.allTags() == ["bluff catch"])
    _ = library.importFiles([fixtures])
    let id = try #require(library.hands(HandFilter()).first?.id)
    try library.addTag(id, "river")
    try library.removeTag(id, "river")
    #expect(try library.allTags() == ["bluff catch", "river"])
    try library.renameTag("river", to: "turn")
    try library.deleteTag("bluff catch")
    #expect(try library.allTags() == ["turn"])
}

@Test func keepsEachProfileInItsOwnDatabase() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("punted-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let main = folder.appendingPathComponent("hands.sqlite")
    var profiles = Profiles(mainDatabase: main)
    #expect(profiles.all.map(\.name) == ["My hands"] && profiles.database(profiles.currentID) == main)

    let test = try profiles.add("  Test   data ")
    #expect(test.name == "Test data")
    #expect(throws: (any Error).self) { try profiles.add("test DATA") }
    try profiles.choose(test.id)
    let other = try Library(path: profiles.database(test.id).path)
    #expect(other.importFiles([fixtures]).added > 0)
    #expect(try Library(path: main.path).count() == 0)

    var reopened = Profiles(mainDatabase: main)
    #expect(reopened.current == test && reopened.all.count == 2)
    try reopened.delete(test.id) // in use, so it stays
    try reopened.delete(Profile.mainID)
    #expect(reopened.all.count == 2)
    try reopened.choose(Profile.mainID)
    try reopened.rename(Profile.mainID, to: "Me")
    try reopened.delete(test.id)
    #expect(reopened.all.map(\.name) == ["Me"])
    #expect(!FileManager.default.fileExists(atPath: reopened.database(test.id).path))
}

@Test func listsEveryonesActionsOnEachStreet() throws {
    var setup = HandBuilder.Setup()
    setup.players = 2; setup.heroPosition = "BB"; setup.heroCards = try #require(HandBuilder.cards("as ad"))
    var b = try HandBuilder(setup)
    try b.apply(.call)
    try b.apply(.check)
    try b.apply(.board(try #require(HandBuilder.cards("2c 7d 9h"))))
    try b.apply(.bet(1))
    try b.apply(.bet(4))
    try b.apply(.fold)
    let moves = StreetLine.moves(try b.hand(winners: [], shown: [:]))
    #expect(moves.count == 3 && moves[1].isEmpty && moves[2].isEmpty)
    #expect(moves[0].map(\.action) == ["bet 50%", "raise to 4bb", "fold"])
    #expect(moves[0].map(\.hero) == [true, false, true])
    #expect(StreetLine.decode(StreetLine.encode(moves)) == moves)
    #expect(StreetLine.decode("") == [[], [], []])
}

@Test func findsExtraMoneyInThePot() throws {
    var setup = HandBuilder.Setup()
    setup.players = 3; setup.heroPosition = "BB"; setup.heroCards = try #require(HandBuilder.cards("as ad"))
    var b = try HandBuilder(setup)
    try b.apply(.fold)
    try b.apply(.fold)
    var hand = try b.hand(winners: [], shown: [:])
    #expect(Extra.of(hand).isEmpty)
    hand.streets.preflop.actions.insert(Action(.cashDrop, amount: 10), at: 0)
    hand.streets.preflop.actions.append(Action(.straddle, player: "x", amount: 2))
    #expect(Extra.of(hand) == ["cash_drop", "extra_blind"])
    var bomb = Hand()
    bomb.streets.preflop.actions = [Action(.ante, player: "a", amount: 5), Action(.ante, player: "b", amount: 5)]
    bomb.streets.flop.board = ["2c", "7d", "9h"]
    #expect(Extra.of(bomb) == ["bomb_pot"])
    var filter = HandFilter(); filter.extras = ["cash_drop"]
    #expect(filter.activeCount == 1)
}
