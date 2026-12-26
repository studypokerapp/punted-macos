import PuntedCore
import SwiftUI

/// Type a hand in: the table, your cards, then each action as it happened.
struct AddHandView: View {
    @Environment(AppModel.self) private var model
    @State private var setup = HandBuilder.Setup()
    @State private var cardText = ""
    @State private var moves: [HandBuilder.Move] = []
    @State private var amount = ""
    @State private var boardText = ""
    @State private var winners: Set<String> = []
    @State private var shown: [String: String] = [:]
    @State private var problem: String?

    /// The hand so far, or why it can't start yet.
    private var built: Result<HandBuilder, Error> {
        Result {
            var s = setup
            s.heroCards = HandBuilder.cards(cardText) ?? []
            var builder = try HandBuilder(s)
            for move in moves { try builder.apply(move) }
            return builder
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Add a hand").font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading).padding(14)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    table
                    Divider()
                    switch built {
                    case .success(let builder): action(builder)
                    case .failure(let error): Text(error.localizedDescription).foregroundStyle(Theme.muted)
                    }
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Button("Undo", systemImage: "arrow.uturn.backward") { moves.removeLast(); winners = []; problem = nil }
                    .disabled(moves.isEmpty).keyboardShortcut("z")
                if let problem { Text(problem).foregroundStyle(Theme.loss).lineLimit(1) }
                Spacer()
                Button("Cancel", role: .cancel) { model.sheet = nil }.keyboardShortcut(.cancelAction)
                Button("Save hand") { save() }.disabled(!finished)
            }
            .padding(12)
        }
        .frame(width: 640, height: 640)
        #if DEBUG
        .onAppear {
            guard ProcessInfo.processInfo.environment["PUNTED_DEMO"] != nil else { return }
            cardText = "As Kd"
            Task { moves = [.bet(3), .fold, .fold, .fold, .fold, .call, .board(["Ah", "7d", "2c"]), .check, .bet(4)] }
        }
        #endif
        // A change to the table starts the actions again.
        .onChange(of: setup) { moves = []; winners = []; problem = nil }
        .onChange(of: cardText) { moves = []; winners = []; problem = nil }
    }

    private var finished: Bool {
        guard case .success(let b) = built else { return false }
        return switch b.stage {
        case .won: true
        case .showdown: !winners.isEmpty
        default: false
        }
    }

    private var table: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
            GridRow {
                Text("Game")
                Picker("Game", selection: $setup.game) { ForEach(Game.allCases, id: \.self) { Text($0.label).tag($0) } }
                    .labelsHidden().fixedSize()
            }
            GridRow {
                Text("Players")
                Stepper("\(setup.players)", value: $setup.players, in: 2...9)
                    .onChange(of: setup.players) { if !setup.positions.contains(setup.heroPosition) { setup.heroPosition = "BTN" } }
            }
            GridRow {
                Text("Blinds")
                HStack { number("Small blind", $setup.sb); Text("/"); number("Big blind", $setup.bb) }
            }
            GridRow { Text("Stacks"); number("Stacks", $setup.stack) }
            GridRow {
                Text("Your seat")
                Picker("Your seat", selection: $setup.heroPosition) { ForEach(setup.positions, id: \.self) { Text($0).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            GridRow {
                Text("Your cards")
                HStack {
                    TextField("Your cards", text: $cardText, prompt: Text(setup.game == .holdem ? "e.g. As Kd" : "e.g. As Ah Kd Kc"))
                        .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 180)
                    CardsView(cards: HandBuilder.cards(cardText) ?? [], width: 24)
                }
            }
        }
    }

    private func number(_ name: String, _ value: Binding<Double>) -> some View {
        TextField(name, value: value, format: .number).labelsHidden().textFieldStyle(.roundedBorder).frame(width: 70)
    }

    @ViewBuilder private func action(_ b: HandBuilder) -> some View {
        history(b)
        switch b.stage {
        case .act(let who):
            VStack(alignment: .leading, spacing: 8) {
                Text("\(who == setup.heroPosition ? "You (\(who))" : who) to act")
                    .font(.headline).foregroundStyle(who == setup.heroPosition ? Theme.accent : Theme.text)
                Text("Pot \(b.pot.formatted()) · stack \(b.stacks[who, default: 0].formatted())").foregroundStyle(Theme.muted)
                HStack {
                    Button("Fold") { play(.fold) }
                    if b.toCall > 0 { Button("Call \(b.toCall.formatted())") { play(.call) } }
                    else { Button("Check") { play(.check) } }
                    if let range = b.raiseRange {
                        let verb = b.bets.values.contains { $0 > 0 } ? "Raise to" : "Bet"
                        TextField("Amount", text: $amount, prompt: Text("\(range.lowerBound.formatted())–\(range.upperBound.formatted())"))
                            .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 100)
                            .onSubmit { raise(range) }
                        Button(verb) { raise(range) }
                        Button(setup.game.isOmaha && range.upperBound < b.stacks[who, default: 0] + b.bets[who, default: 0] ? "Pot" : "All-in") {
                            play(.bet(range.upperBound))
                        }
                    }
                }
            }
        case .board(let count):
            VStack(alignment: .leading, spacing: 8) {
                Text(count == 3 ? "Flop cards" : b.board.count == 3 ? "Turn card" : "River card").font(.headline)
                HStack {
                    TextField("Board", text: $boardText, prompt: Text(count == 3 ? "e.g. 2c 7d 9h" : "e.g. Qs"))
                        .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 140)
                        .onSubmit { deal() }
                    CardsView(cards: HandBuilder.cards(boardText) ?? [], width: 24)
                    Button("Deal") { deal() }
                }
            }
        case .showdown(let contenders):
            VStack(alignment: .leading, spacing: 8) {
                Text("Showdown: who won?").font(.headline)
                Text("Tick more than one for a split pot. Opponent cards are optional.").foregroundStyle(Theme.muted)
                ForEach(contenders, id: \.self) { who in
                    HStack {
                        Toggle(who == setup.heroPosition ? "You (\(who))" : who, isOn: Binding(
                            get: { winners.contains(who) }, set: { if $0 { winners.insert(who) } else { winners.remove(who) } }))
                            .toggleStyle(.checkbox).frame(width: 140, alignment: .leading)
                        if who != setup.heroPosition {
                            TextField("Cards of \(who)", text: Binding(get: { shown[who] ?? "" }, set: { shown[who] = $0 }),
                                      prompt: Text("Their cards"))
                                .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 140)
                            CardsView(cards: HandBuilder.cards(shown[who] ?? "") ?? [], width: 20)
                        }
                    }
                }
            }
        case .won(let who):
            Text("\(who == setup.heroPosition ? "You win" : "\(who) wins") \(b.pot.formatted()). Save the hand.").font(.headline)
        }
    }

    /// What has happened so far, one line per street.
    private func history(_ b: HandBuilder) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Streets.names, id: \.self) { name in
                let street = b.streets[name]
                if !street.actions.isEmpty || !street.board.isEmpty {
                    HStack(alignment: .firstTextBaseline) {
                        Text(name.capitalized).bold().frame(width: 60, alignment: .leading)
                        if !street.board.isEmpty { CardsView(cards: street.board, width: 18) }
                        Text(street.actions.map(words).joined(separator: ", ")).foregroundStyle(Theme.muted)
                    }
                }
            }
        }
        .font(.callout)
    }

    private func words(_ a: Action) -> String {
        let amount = a.amount.map { " \($0.formatted())" } ?? ""
        let verb = switch a.type {
        case .sb: "posts"
        case .bb: "posts"
        case .raise: "raises to"
        case .bet: "bets"
        case .call: "calls"
        case .check: "checks"
        case .fold: "folds"
        case .uncalledReturn: "takes back"
        default: a.type.rawValue
        }
        return "\(a.player ?? "") \(verb)\(amount)"
    }

    private func play(_ move: HandBuilder.Move) {
        guard case .success(var b) = built else { return }
        do {
            try b.apply(move)
            moves.append(move)
            amount = ""; boardText = ""; problem = nil
        } catch { problem = error.localizedDescription }
    }

    private func raise(_ range: ClosedRange<Double>) {
        guard let value = Double(amount.replacingOccurrences(of: ",", with: ".")), range.contains(value) else {
            problem = "Enter an amount from \(range.lowerBound.formatted()) to \(range.upperBound.formatted())."
            return
        }
        play(.bet(value))
    }

    private func deal() {
        guard let cards = HandBuilder.cards(boardText) else { problem = "Cards look like As or 10h."; return }
        play(.board(cards))
    }

    private func save() {
        guard case .success(let b) = built else { return }
        do {
            var seen: [String: [String]] = [:]
            for (who, text) in shown where !text.isEmpty {
                guard let cards = HandBuilder.cards(text) else { throw HandBuilder.Invalid("Check the cards shown by \(who).") }
                seen[who] = cards
            }
            model.addHand(try b.hand(winners: winners, shown: seen))
        } catch { problem = error.localizedDescription }
    }
}
