import PuntedCore
import PuntedStore
import SwiftUI

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var order = [KeyPathComparator(\HandRow.playedAt, order: .reverse)]

    static let games: [Game] = [.holdem, .plo4, .plo5, .plo6, .plo4hl, .plo5hl]

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            HStack {
                Picker("Game", selection: $model.filter.game) {
                    Text("All").tag(Game?.none)
                    ForEach(Self.games, id: \.self) { Text($0.label).tag(Game?.some($0)) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Text("\(model.rows.count.formatted()) of \(model.total.formatted()) hands").foregroundStyle(Theme.muted).monospacedDigit()
            }
            .padding(10)

            if model.total == 0 {
                ContentUnavailableView {
                    Label("No hands yet", systemImage: "suit.spade")
                } description: {
                    Text("Drop GGPoker .txt or .zip exports here. Everything stays on this Mac.")
                } actions: {
                    Button("Import Hands…") { model.chooseFiles() }.buttonStyle(.borderedProminent)
                }
            } else if model.rows.isEmpty {
                ContentUnavailableView {
                    Label("No matching hands", systemImage: "line.3.horizontal.decrease.circle")
                } actions: {
                    Button("Clear filters") { model.filter = HandFilter() }
                }
            } else {
                table
            }
        }
        .onChange(of: order) { _, new in
            guard let first = new.first else { return }
            var f = model.filter
            f.ascending = first.order == .forward
            switch first.keyPath {
            case \HandRow.potBB: f.sort = .pot
            case \HandRow.netBB: f.sort = .result
            default: f.sort = .date
            }
            model.filter = f
        }
    }

    private var table: some View {
        @Bindable var model = model
        return Table(model.rows, selection: $model.selection, sortOrder: $order) {
            TableColumn("★") { row in
                Button { model.setStar(row.id, !row.starred) } label: {
                    Image(systemName: row.starred ? "star.fill" : "star").foregroundStyle(row.starred ? Theme.accent : Theme.line)
                }.buttonStyle(.plain)
            }.width(24)
            TableColumn("Played", value: \.playedAt) { Text($0.playedAt.dropFirst(5).prefix(11)).monospacedDigit() }.width(90)
            TableColumn("Game") { row in
                VStack(alignment: .leading) {
                    Text(row.game.label)
                    Text(row.label).font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }.width(min: 90, ideal: 130)
            TableColumn("Pos") { Text($0.position) }.width(48)
            TableColumn("Hand") { CardsView(cards: $0.heroCards, width: 20) }.width(min: 90, ideal: 134)
            TableColumn("Board") { CardsView(cards: $0.board, width: 20) }.width(min: 112, ideal: 116)
            TableColumn("Pot", value: \.potBB) { Text("\($0.potBB.formatted()) bb").monospacedDigit() }.width(70)
            TableColumn("Result", value: \.netBB) { row in
                Text("\(row.netBB > 0 ? "+" : "")\(row.netBB.formatted()) bb").monospacedDigit()
                    .foregroundStyle(row.netBB > 0 ? Theme.win : row.netBB < 0 ? Theme.loss : Theme.muted)
            }.width(76)
        }
        .id(model.generation)
        .contextMenu(forSelectionType: HandRow.ID.self) { ids in
            if let id = ids.first { Button("Replay") { model.show(id) } }
        } primaryAction: { ids in
            if let id = ids.first { model.show(id) }
        }
    }
}
