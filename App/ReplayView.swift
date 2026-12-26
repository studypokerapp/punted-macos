import AppKit
import PuntedCore
import PuntedStore
import SwiftUI

struct ReplayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    let detail: HandDetail
    private let replay: Replay

    @State private var step: Int
    @State private var playing = false
    @State private var notes: String
    @AppStorage("inBB") private var inBB = true
    @FocusState private var focus: Field?

    private enum Field { case table, notes }

    init(detail: HandDetail) {
        self.detail = detail
        replay = Replay(detail.hand)
        #if DEBUG
        let start = ProcessInfo.processInfo.environment["PUNTED_STEP"].flatMap(Int.init) ?? 0
        #else
        let start = 0
        #endif
        _step = State(initialValue: max(0, min(start, replay.count - 1)))
        _notes = State(initialValue: detail.notes)
    }

    private var amounts: Amounts { Amounts(detail.hand, inBB: inBB) }
    private var position: Int? { model.rows.firstIndex { $0.id == detail.row } }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 12).frame(height: 44)
            Divider()
            HStack(spacing: 0) {
                PokerTableView(replay: replay, step: step, amounts: amounts).padding(10)
                Divider()
                side.frame(width: 260)
            }
            Divider()
            controls.padding(.horizontal, 12).frame(height: 48)
        }
        .focusable().focusEffectDisabled().focused($focus, equals: .table)
        .onAppear { focus = .table }
        .onKeyPress(.rightArrow) { key { go(step + 1) } }
        .onKeyPress(.leftArrow) { key { go(step - 1) } }
        .onKeyPress(.upArrow) { key { model.step(-1) } }
        .onKeyPress(.downArrow) { key { model.step(1) } }
        .onKeyPress(.space) { key { play() } }
        .onChange(of: detail.notes) { _, new in notes = new }
        // Esc leaves a text field first, then closes the replay.
        .onExitCommand { if focus == .table { dismissWindow(id: "replay") } else { focus = .table } }
        .task(id: playing) {
            while playing && step < replay.count - 1 {
                try? await Task.sleep(for: .seconds(1.1))
                if Task.isCancelled { return }
                go(step + 1)
            }
            playing = false
        }
    }

    /// Shortcuts stand aside while you are typing, or a space could never be typed.
    private func key(_ action: () -> Void) -> KeyPress.Result {
        if focus == .notes || NSApp.keyWindow?.firstResponder is NSTextView { return .ignored }
        action()
        return .handled
    }

    private func go(_ to: Int) { step = max(0, min(replay.count - 1, to)) }

    private func play() {
        if !playing && step == replay.count - 1 { step = 0 }
        playing.toggle()
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button("Previous hand", systemImage: "chevron.up") { model.step(-1) }
                .labelStyle(.iconOnly).disabled(position.map { $0 == 0 } ?? true).help("Previous hand in the list (↑)")
            Button("Next hand", systemImage: "chevron.down") { model.step(1) }
                .labelStyle(.iconOnly).disabled(position.map { $0 == model.rows.count - 1 } ?? true).help("Next hand in the list (↓)")
            if let position { Text("Hand \((position + 1).formatted()) of \(model.rows.count.formatted())").monospacedDigit() }
            Text("\(detail.hand.gameType.label) · \(detail.hand.gameLabel)").font(.headline).lineLimit(1)
            Text(detail.shared ? "Shared with you" : String(detail.hand.dateTime.prefix(16))).foregroundStyle(Theme.muted).lineLimit(1)
            Spacer()
            let net = detail.hand.bb == 0 ? 0 : detail.hand.heroNet
            Text("\(net > 0 ? "+" : "")\(amounts.text(net))").font(.headline).monospacedDigit()
                .foregroundStyle(net > 0 ? Theme.win : net < 0 ? Theme.loss : Theme.muted).help("Your result in this hand")
            Button(detail.starred ? "Unfavorite" : "Favorite", systemImage: detail.starred ? "star.fill" : "star") {
                model.setStar(detail.row, !detail.starred)
            }.labelStyle(.iconOnly).help("Star this hand")
            AskAIButton(id: detail.row)
            ShareMenu(id: detail.row, step: step, inBB: inBB)
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button("Start", systemImage: "backward.end.fill") { go(0) }
            Button("Back", systemImage: "backward.fill") { go(step - 1) }.help("Back (←)")
            Button(playing ? "Pause" : "Play", systemImage: playing ? "pause.fill" : "play.fill") { play() }
                .buttonStyle(.borderedProminent).help("Play or pause (space)")
            Button("Next", systemImage: "forward.fill") { go(step + 1) }.help("Next (→)")
            Text("Step \(step + 1) / \(replay.count)").monospacedDigit().foregroundStyle(Theme.muted)
            Spacer()
            Text("← → step · ↑ ↓ hand · space play · esc close").font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
            Picker("Amounts in", selection: $inBB) {
                Text("BB").tag(true)
                Text(detail.hand.format == "cash" ? (detail.hand.currency ?? "$") : "Chips").tag(false)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        }
    }

    private var side: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(replay.steps.enumerated()), id: \.offset) { i, item in
                            stepRow(i, item).id(i)
                        }
                    }
                }
                .onChange(of: step) { _, new in proxy.scrollTo(new) }
            }
            Divider()
            Text("Tags").font(.caption).foregroundStyle(Theme.muted)
            TagPicker(model: model, id: detail.row, tags: detail.tags)
            Text("Notes").font(.caption).foregroundStyle(Theme.muted)
            TextEditor(text: $notes).frame(height: 80).scrollContentBackground(.hidden)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 6))
                .overlay(alignment: .topLeading) {
                    if notes.isEmpty { Text("Write a note…").foregroundStyle(Theme.muted).padding(.leading, 6).allowsHitTesting(false) }
                }
                .focused($focus, equals: .notes)
                .onChange(of: notes) { _, new in if new != detail.notes { model.setNotes(detail.row, new) } }
        }
        .padding(10)
    }

    /// Streets get a header with their cards; actions read as short lines.
    private func stepRow(_ i: Int, _ item: Replay.Step) -> some View {
        Button { go(i) } label: {
            Group {
                switch item.kind {
                case .start: Text("Preflop").font(.headline)
                case .street(let name, let cards):
                    HStack(spacing: 8) {
                        Text(name.capitalized).font(.headline)
                        CardsView(cards: cards, width: 18)
                        Spacer()
                        Text(amounts.text(replay.state(at: i).pot)).font(.caption).foregroundStyle(Theme.muted)
                    }
                    .padding(.top, 6)
                case .action(let a):
                    HStack(spacing: 6) {
                        Text(line(a, item.percent)).font(.callout)
                        if a.type == .shows { CardsView(cards: a.cards ?? [], width: 16) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(i == step ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: 5))
            .overlay(alignment: .leading) { if i == step { Capsule().fill(Theme.accent).frame(width: 3) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func line(_ a: Action, _ percent: Int?) -> String {
        let hero = a.player == detail.hand.heroName
        let who = hero ? "You" : a.player.map { replay.positions[$0] ?? $0 } ?? ""
        let amount = amounts.text(a.amount ?? 0)
        let size = percent.map { " · \($0)% pot" } ?? ""
        let allin = a.allin == true ? " · all-in" : ""
        func verb(_ you: String, _ they: String) -> String { "\(who) \(hero ? you : they)" }
        return switch a.type {
        case .check: verb("check", "checks")
        case .call: "\(verb("call", "calls")) \(amount)\(allin)"
        case .bet: "\(verb("bet", "bets")) \(amount)\(size)\(allin)"
        case .raise: "\(verb("raise", "raises")) to \(amount)\(size)\(allin)"
        case .shows: verb("show", "shows")
        case .collected: "\(verb("win", "wins")) \(amount)"
        case .uncalledReturn: "\(amount) returned to \(hero ? "you" : who)"
        case .cashoutReceived: "\(verb("cash", "cashes")) out \(amount)"
        default: "\(who) \(a.type.rawValue.replacingOccurrences(of: "_", with: " ")) \(amount)"
        }
    }
}
