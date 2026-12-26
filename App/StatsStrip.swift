import PuntedStore
import SwiftUI

/// A few numbers kept above the list, following the filter, with where you lose by position.
struct StatsStrip: View {
    @Environment(AppModel.self) private var model
    @State private var statistics: Statistics?

    private struct Wanted: Equatable { let filter: HandFilter; let hands, total: Int; let profile: String }

    var body: some View {
        // Always something to attach the task to: an empty view never starts it.
        VStack(spacing: 0) {
            if let statistics, statistics.total.hands > 0 { content(statistics) }
            else { Color.clear.frame(height: 1) }
        }
        .task(id: Wanted(filter: model.filter, hands: model.rows.count, total: model.total, profile: model.profiles.currentID)) {
            guard let library = model.library else { return }
            do {
                let found = try await StatisticsView.count(library, model.filter)
                if !Task.isCancelled { statistics = found }
            } catch { model.message = error.localizedDescription }
        }
    }

    private func content(_ s: Statistics) -> some View {
        let t = s.total
        let narrowed = model.filter.activeCount > 0
        let hidden = Set(Stat.decided(t, narrowed ? model.filter : nil).map(\.stat))
        return VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    number(narrowed ? "Filtered" : "All hands", t.hands.formatted())
                    number("Result", Show.signed(t.netBB) + " bb", Show.tint(t.netBB))
                    if narrowed { number("Per hand", Show.signed(t.netBB / Double(t.hands)) + " bb", Show.tint(t.netBB)) }
                    else { number("bb/100", Show.signed(t.bbPer100), Show.tint(t.bbPer100)) }
                    if !hidden.contains(.won) { number("Won", Show.percent(t.wonPercent), help: "Hands where you ended up chips") }
                    stat(.sawFlop, hidden, "Saw flop", t.sawFlopPercent)
                    stat(.vpip, hidden, "VPIP", t.vpipPercent, help: "Put chips in preflop by choice")
                    stat(.pfr, hidden, "PFR", t.pfrPercent, help: "Raised preflop")
                    stat(.threeBet, hidden, "3-bet", t.threeBetPercent, help: "Re-raised when facing one raise")
                    stat(.cbet, hidden, "C-bet", t.cbetPercent, help: "Bet the flop after raising last preflop")
                    stat(.showdown, hidden, "Showdown", t.showdownPercent, help: "Went to showdown, out of hands that saw the flop")
                    stat(.wonAtShowdown, hidden, "Won at SD", t.wonAtShowdownPercent)
                }
            }
            positions(s.positions)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
    }

    /// Result by position. The one that has lost the most is outlined; clicking one filters to it.
    private func positions(_ groups: [Statistics.Group]) -> some View {
        let sorted = groups.filter { !$0.name.isEmpty }.sorted { StatisticsView.rank($0.name) < StatisticsView.rank($1.name) }
        let worst = sorted.count > 1 ? sorted.filter { $0.netBB < 0 }.min { $0.netBB < $1.netBB }?.name : nil
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(sorted) { group in
                    let picked = model.filter.seats == [group.name]
                    Button { model.filter.seats = picked ? [] : [group.name] } label: {
                        HStack(spacing: 5) {
                            Text(group.name).fontWeight(.semibold)
                            Text(Show.signed(group.netBB)).foregroundStyle(Show.tint(group.netBB))
                            Text("\(group.hands.formatted())×").foregroundStyle(Theme.muted)
                        }
                        .font(.caption).monospacedDigit()
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(picked ? Theme.accent.opacity(0.28) : Theme.raised, in: Capsule())
                        .overlay { if group.name == worst { Capsule().strokeBorder(Theme.loss, lineWidth: 1.5) } }
                    }
                    .buttonStyle(.plain)
                    .help("\(group.name): \(Show.signed(group.netBB)) bb over \(group.hands.formatted()) hands"
                          + (group.name == worst ? ". Your biggest loss here." : "")
                          + (picked ? " Click to show every position." : " Click to show only these."))
                }
            }
            .padding(1)
        }
    }

    @ViewBuilder private func stat(_ stat: Stat, _ hidden: Set<Stat>, _ title: String, _ value: Double?, help: String = "") -> some View {
        if !hidden.contains(stat), value != nil { number(title, Show.percent(value), help: help) }
    }

    private func number(_ title: String, _ value: String, _ color: Color = Theme.text, help: String = "") -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).foregroundStyle(Theme.muted)
            Text(value).font(.callout.weight(.semibold)).monospacedDigit().foregroundStyle(color)
        }
        .fixedSize()
        .help(help)
    }
}
