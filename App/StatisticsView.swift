import Charts
import PuntedStore
import SwiftUI

/// Statistics for the filtered hands, or for every hand of the current game.
struct StatisticsView: View {
    @Environment(AppModel.self) private var model
    @State private var statistics: Statistics?
    /// Starts on the filtered hands whenever a filter is on.
    @State private var everything = false

    private static let positionOrder = ["UTG", "UTG+1", "UTG+2", "MP", "LJ", "HJ", "CO", "BTN", "BTN/SB", "SB", "BB"]
    static func rank(_ position: String) -> Int { positionOrder.firstIndex(of: position) ?? 99 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(model.filter.game?.label ?? "") statistics").font(.title3.bold())
                Spacer()
                if model.filter.activeCount > 0 {
                    Picker("Hands to count", selection: $everything) {
                        Text("Filtered (\(model.rows.count.formatted()))").tag(false)
                        Text("All hands").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                } else {
                    Text("All hands. Turn on filters to count only some.").foregroundStyle(Theme.muted)
                }
                Button("Filters…") { model.sheet = .filters }
            }
            .padding(14)
            Divider()
            if let statistics, statistics.total.hands > 0 {
                content(statistics)
            } else {
                ContentUnavailableView("No hands to count", systemImage: "chart.bar").frame(maxHeight: .infinity)
            }
            Divider()
            HStack {
                Spacer()
                Button("Done") { model.sheet = nil }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 760, height: 610)
        .task(id: Wanted(filter: model.filter, everything: everything)) {
            guard let library = model.library else { return }
            let filter = everything ? model.filter.cleared() : model.filter
            do { statistics = try await Self.count(library, filter) }
            catch { model.message = error.localizedDescription }
        }
    }

    private struct Wanted: Equatable { let filter: HandFilter; let everything: Bool }

    nonisolated static func count(_ library: Library, _ filter: HandFilter) async throws -> Statistics {
        try library.statistics(filter)
    }

    /// Looking at a selection of hands rather than all of them.
    private var narrowed: Bool { !everything && model.filter.activeCount > 0 }

    private func content(_ s: Statistics) -> some View {
        let t = s.total
        let fixed = Stat.decided(t, narrowed ? model.filter : nil)
        let hidden = Set(fixed.map(\.stat))
        let positions = s.positions.sorted {
            Self.rank($0.name) < Self.rank($1.name)
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                section("Results", across: hidden.isDisjoint(with: [.won, .lost]) ? 5 : 4) {
                    tile("Hands", t.hands.formatted())
                    tile("Result", Show.signed(t.netBB) + " bb", Show.tint(t.netBB))
                    // Per 100 hands means nothing for hand-picked ones.
                    if narrowed { tile("Average per hand", Show.signed(t.netBB / Double(max(t.hands, 1))) + " bb", Show.tint(t.netBB)) }
                    else { tile("bb / 100 hands", Show.signed(t.bbPer100), Show.tint(t.bbPer100)) }
                    if !hidden.contains(.won) {
                        tile("Hands won", "\(t.won.formatted()) (\(Show.percent(t.wonPercent)))", detail: Show.signed(t.wonBB) + " bb", Show.tint(t.wonBB),
                             help: "Hands where you ended up chips")
                    }
                    if !hidden.contains(.lost) {
                        tile("Hands lost", "\(t.lost.formatted()) (\(Show.percent(t.lostPercent)))", detail: Show.signed(t.lostBB) + " bb", Show.tint(t.lostBB),
                             help: "Hands where you ended down chips")
                    }
                }
                section("How you played") {
                    stat(.sawFlop, hidden, "Saw flop", t.sawFlopPercent)
                    stat(.vpip, hidden, "VPIP", t.vpipPercent, help: "Put chips in preflop by choice")
                    stat(.pfr, hidden, "PFR", t.pfrPercent, help: "Raised preflop")
                    stat(.threeBet, hidden, "3-bet", t.threeBetPercent, help: "Re-raised when facing one raise")
                    stat(.cbet, hidden, "C-bet flop", t.cbetPercent, help: "Bet the flop after raising last preflop")
                    stat(.showdown, hidden, "Went to showdown", t.showdownPercent, help: "Out of hands that saw the flop")
                    stat(.wonAtShowdown, hidden, "Won at showdown", t.wonAtShowdownPercent)
                    if let factor = t.aggressionFactor {
                        tile("Aggression factor", factor.formatted(.number.precision(.fractionLength(1))), help: "Postflop bets and raises per call")
                    }
                }
                let words = fixed.map(\.words).filter { !$0.isEmpty }
                if !words.isEmpty {
                    Text("True of every hand here, so not counted above: \(words.joined(separator: ", ")).")
                        .font(.caption).foregroundStyle(Theme.muted)
                }
                if t.hands > 1 {
                    Text(narrowed ? "Running total of these hands (bb)" : "Result over time (bb)").font(.headline)
                    Chart(points(s.curve), id: \.hand) {
                        LineMark(x: .value("Hand", $0.hand), y: .value("Big blinds", $0.total)).foregroundStyle(Theme.accent)
                    }
                    .chartXScale(domain: 0...s.curve.count)
                    .frame(height: 160)
                }
                Text("By position").font(.headline)
                table(positions, hidden)
            }
            .padding(14)
        }
    }

    private func section(_ title: String, across: Int = 4, @ViewBuilder _ tiles: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: across), spacing: 8) { tiles() }
        }
    }

    /// A percentage tile, left out when the filter decides it or there was never a chance.
    @ViewBuilder private func stat(_ stat: Stat, _ hidden: Set<Stat>, _ title: String, _ value: Double?, help: String = "") -> some View {
        if !hidden.contains(stat), value != nil { tile(title, Show.percent(value), help: help) }
    }

    private func table(_ positions: [Statistics.Group], _ hidden: Set<Stat>) -> some View {
        var columns: [(String, (Statistics.Group) -> String, Bool)] = [("Hands", { $0.hands.formatted() }, false)]
        if !hidden.contains(.vpip) { columns.append(("VPIP", { Show.percent($0.vpipPercent) }, false)) }
        if !hidden.contains(.pfr) { columns.append(("PFR", { Show.percent($0.pfrPercent) }, false)) }
        if !hidden.contains(.threeBet) { columns.append(("3-bet", { Show.percent($0.threeBetPercent) }, false)) }
        columns.append(("Result", { Show.signed($0.netBB) }, true))
        if narrowed { columns.append(("Per hand", { Show.signed($0.netBB / Double(max($0.hands, 1))) }, true)) }
        else { columns.append(("bb/100", { Show.signed($0.bbPer100) }, true)) }
        return Grid(alignment: .trailing, horizontalSpacing: 22, verticalSpacing: 5) {
            GridRow {
                Text("Position").font(.caption).foregroundStyle(Theme.muted).gridColumnAlignment(.leading)
                ForEach(columns, id: \.0) { Text($0.0).font(.caption).foregroundStyle(Theme.muted) }
            }
            ForEach(positions) { p in
                GridRow {
                    Text(p.name.isEmpty ? "–" : p.name)
                    ForEach(columns, id: \.0) { _, value, coloured in
                        Text(value(p)).foregroundStyle(coloured ? Show.tint(p.netBB) : Theme.text)
                    }
                }
                .monospacedDigit()
            }
        }
    }

    /// A few hundred points draw the same line as thousands.
    private func points(_ curve: [Double]) -> [(hand: Int, total: Double)] {
        let every = max(1, curve.count / 400)
        var out = [(hand: 0, total: 0.0)]
        for (i, total) in curve.enumerated() where i % every == 0 || i == curve.count - 1 { out.append((i + 1, total)) }
        return out
    }

    private func tile(_ title: String, _ value: String, _ color: Color = Theme.text, detail: String? = nil,
                      _ detailColor: Color = Theme.text, help: String = "") -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(Theme.muted)
            Text(value).font(.title2.bold()).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
            if let detail { Text(detail).font(.callout).monospacedDigit().foregroundStyle(detailColor) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8))
        .help(help)
    }
}

/// The statistics a filter can make meaningless.
enum Stat: Hashable {
    case sawFlop, vpip, pfr, threeBet, cbet, showdown, wonAtShowdown, won, lost

    /// Numbers that are the same for every selected hand say nothing about how you play,
    /// only about the filter. Give a nil filter when every hand is counted.
    static func decided(_ t: Statistics.Group, _ filter: HandFilter?) -> [(stat: Stat, words: String)] {
        guard let filter else { return [] }
        var out: [(Stat, String)] = []
        func every(_ stat: Stat, _ percent: Double?, _ all: String, _ none: String) {
            if percent == 100 { out.append((stat, all)) } else if percent == 0 { out.append((stat, none)) }
        }
        every(.sawFlop, t.sawFlopPercent, "saw the flop", "ended before the flop")
        every(.vpip, t.vpipPercent, "put chips in preflop", "put nothing in preflop by choice")
        every(.pfr, t.pfrPercent, "raised preflop", "never raised preflop")
        every(.showdown, t.showdownPercent, "went to showdown", "had no showdown")
        // These two are only settled when the filter asks for the action itself.
        if filter.preflopActions == ["3bet"] { out.append((.threeBet, "3-bet")) }
        if filter.flopActions == ["cbet"] { out.append((.cbet, "c-bet the flop")) }
        if let won = filter.heroWon {
            out.append((won ? .lost : .won, won ? "won chips" : "did not win"))
            out.append((.wonAtShowdown, ""))
        }
        return out
    }
}

/// How numbers are written in statistics.
enum Show {
    static func percent(_ value: Double?) -> String {
        value.map { $0.formatted(.number.precision(.fractionLength(1))) + "%" } ?? "–"
    }
    static func signed(_ value: Double) -> String {
        (value > 0 ? "+" : "") + value.formatted(.number.precision(.fractionLength(0...1)))
    }
    static func tint(_ value: Double) -> Color { value > 0 ? Theme.win : value < 0 ? Theme.loss : Theme.text }
}
