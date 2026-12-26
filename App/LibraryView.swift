import PuntedCore
import PuntedStore
import SwiftUI

/// The table's columns, in order. `standard` ones show until you hide them.
private enum Column: String, CaseIterable {
    case star, played, game, position, players, hand, board, flop, turn, river, heroFlop, heroTurn, heroRiver, pot, result, tags, notes, stack, potType, line

    var title: String {
        switch self {
        case .star: "Favorite"
        case .played: "Played"
        case .game: "Stakes"
        case .position: "Position"
        case .players: "Players"
        case .hand: "Hand"
        case .board: "Board"
        case .flop: "Flop action"
        case .turn: "Turn action"
        case .river: "River action"
        case .heroFlop: "Hero flop action"
        case .heroTurn: "Hero turn action"
        case .heroRiver: "Hero river action"
        case .pot: "Pot"
        case .result: "Result"
        case .stack: "Stack"
        case .potType: "Pot type"
        case .line: "Your actions"
        case .tags: "Tags"
        case .notes: "Notes"
        }
    }
    var standard: Bool { ![.heroFlop, .heroTurn, .heroRiver, .stack, .potType, .line].contains(self) }
}

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var order = [KeyPathComparator(\HandRow.playedAt, order: .reverse)]
    @AppStorage("showStats") private var showStats = false
    @AppStorage("handColumns") private var columns = TableColumnCustomization<HandRow>()

    var body: some View {
        VStack(spacing: 0) {
            header.padding(10)
            if showStats { StatsStrip().padding(.horizontal, 10).padding(.bottom, 8) }
            BulkBar().padding(.horizontal, 12).padding(.bottom, 8)
            if model.filter.activeCount > 0 { ActiveFilters().padding(.horizontal, 10).padding(.bottom, 8) }
            if model.filter.game.map({ !model.hasHands($0) }) ?? false {
                ContentUnavailableView {
                    Label("No \(model.filter.game?.label ?? "") hands yet", systemImage: "suit.spade")
                } description: {
                    Text("Import a GGPoker hand history that contains \(model.filter.game?.label ?? "these") hands and they appear here.")
                } actions: {
                    Button("Import Hands…") { model.chooseFiles() }
                }
                .frame(maxHeight: .infinity)
            } else if model.rows.isEmpty {
                ContentUnavailableView {
                    Label("No matching hands", systemImage: "line.3.horizontal.decrease.circle")
                } actions: {
                    Button("Clear filters") { model.filter = model.filter.cleared() }
                }
                .frame(maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    table
                        .onChange(of: model.open?.row) { _, row in
                            if let row { model.reveal(row); proxy.scrollTo(row) }
                        }
                        // A new filter or sort starts from the top.
                        .onChange(of: model.results) { _, _ in
                            if let first = model.listed.first?.id { proxy.scrollTo(first) }
                        }
                }
                // Touching the sidebar, the table slides under it and sizes its columns too wide.
                .padding(.leading, 1)
            }
            pager.padding(.horizontal, 12).padding(.vertical, 5)
        }
        .onChange(of: order) { _, new in
            guard let first = new.first else { return }
            var f = model.filter
            f.ascending = first.order == .forward
            switch first.keyPath {
            case \HandRow.potBB: f.sort = .pot
            case \HandRow.netBB: f.sort = .result
            case \HandRow.stackBB: f.sort = .stack
            default: f.sort = .date
            }
            model.filter = f
        }
    }

    private var pager: some View {
        let first = model.page * model.pageSize
        let shown = model.rows.isEmpty ? "0 hands"
            : "\((first + 1).formatted())–\((first + model.listed.count).formatted()) of \(model.rows.count.formatted()) hands"
        @Bindable var model = model
        return HStack(spacing: 6) {
            Picker("Hands per page", selection: $model.pageSize) {
                ForEach(AppModel.pageSizes, id: \.self) { Text("\($0) per page").tag($0) }
            }
            .labelsHidden().fixedSize()
            Spacer()
            if model.isLoading { ProgressView().controlSize(.mini) }
            Text(shown).foregroundStyle(Theme.muted).padding(.trailing, 6)
            if model.pages > 1 {
                turn("First page", "chevron.left.2", to: 0, enabled: model.page > 0)
                turn("Previous page", "chevron.left", to: model.page - 1, enabled: model.page > 0).keyboardShortcut("[")
                Text("Page \((model.page + 1).formatted()) of \(model.pages.formatted())")
                turn("Next page", "chevron.right", to: model.page + 1, enabled: model.page < model.pages - 1).keyboardShortcut("]")
                turn("Last page", "chevron.right.2", to: model.pages - 1, enabled: model.page < model.pages - 1)
            }
        }
        .font(.callout).monospacedDigit().controlSize(.small)
    }

    private func turn(_ title: String, _ icon: String, to page: Int, enabled: Bool) -> some View {
        Button(title, systemImage: icon) { model.turn(to: page) }
            .labelStyle(.iconOnly).disabled(!enabled).help(title)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 4)
            Button { model.sheet = .filters } label: {
                Label(model.filter.activeCount == 0 ? "Filters" : "Filters (\(model.filter.activeCount))",
                      systemImage: "line.3.horizontal.decrease.circle")
            }
            .keyboardShortcut("f").fixedSize()
            Menu {
                ForEach(Column.allCases, id: \.self) { column in
                    Toggle(column.title, isOn: visible(column))
                }
            } label: {
                Label("Columns", systemImage: "rectangle.split.3x1").labelStyle(.titleAndIcon)
            }
            .fixedSize()
            Button("View statistics", systemImage: "chart.bar") { model.sheet = .statistics }.fixedSize()
        }
    }

    private func visible(_ column: Column) -> Binding<Bool> {
        Binding(
            get: {
                let now = columns[visibility: column.rawValue]
                return now == .visible || (now == .automatic && column.standard)
            },
            set: { columns[visibility: column.rawValue] = $0 ? .visible : .hidden })
    }

    private var table: some View {
        @Bindable var model = model
        return Table(model.listed, selection: $model.selection, sortOrder: $order, columnCustomization: $columns) {
            firstColumns
            cardColumns
            actionColumns
            heroColumns
            moneyColumns
            extraColumns
        }
        .contextMenu(forSelectionType: HandRow.ID.self) { ids in
            if ids.count == 1, let id = ids.first {
                Button("Replay") { model.replay(id) }
                Button("Copy for AI") { _ = model.copyForAI(id) }
            }
            if !ids.isEmpty {
                Button("Favorite") { model.favorite(ids, true) }
                Menu("Add tag") { TagMenuItems(model: model, ids: ids) }
            }
        } primaryAction: { ids in
            if let id = ids.first { model.replay(id) }
        }
    }

    @TableColumnBuilder<HandRow, KeyPathComparator<HandRow>>
    private var firstColumns: some TableColumnContent<HandRow, KeyPathComparator<HandRow>> {
            TableColumn("") { (row: HandRow) in
                let on = model.checked.contains(row.id)
                Button { model.check(row.id) } label: {
                    Image(systemName: on ? "checkmark.square.fill" : "square")
                        .foregroundStyle(on ? Theme.accent : Theme.muted)
                        .frame(width: 20, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("Select hand").accessibilityAddTraits(on ? .isSelected : [])
            }
            .width(22).customizationID("check").disabledCustomizationBehavior(.visibility)
            TableColumn("") { (row: HandRow) in
                // Drawn by hand: a system button in every row is slow to scroll.
                Button { model.replay(row.id) } label: {
                    Image(systemName: "play.fill").font(.caption).foregroundStyle(Theme.text)
                        .frame(width: 28, height: 18).background(Theme.raised, in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain).accessibilityLabel("Replay").help("Replay this hand")
            }
            .width(34).customizationID("replay").disabledCustomizationBehavior(.visibility)
                TableColumn("★") { (row: HandRow) in
                    Button { model.setStar(row.id, !row.starred) } label: {
                        Image(systemName: row.starred ? "star.fill" : "star").foregroundStyle(row.starred ? Theme.accent : Theme.line)
                    }.buttonStyle(.plain)
                }.width(22).customizationID(Column.star.rawValue)
                TableColumn("Played", value: \HandRow.playedAt) { (row: HandRow) in Text(row.playedAt.dropFirst(5).prefix(11)).monospacedDigit() }
                    .width(86).customizationID(Column.played.rawValue)
                TableColumn("Stakes") { (row: HandRow) in Text(row.label).lineLimit(1) }.width(min: 104, ideal: 110, max: 180).customizationID(Column.game.rawValue)
                TableColumn("Pos") { (row: HandRow) in Text(row.position) }.width(46).customizationID(Column.position.rawValue)
                TableColumn("Players") { (row: HandRow) in
                    Text(row.players.isEmpty ? "–" : row.players == "heads_up" ? "Heads-up" : "Multiway")
                        .foregroundStyle(row.players.isEmpty ? Theme.muted : Theme.text)
                        .help("Players who saw the flop")
                }
                .width(70).customizationID(Column.players.rawValue)
    }

    @TableColumnBuilder<HandRow, KeyPathComparator<HandRow>>
    private var cardColumns: some TableColumnContent<HandRow, KeyPathComparator<HandRow>> {
                TableColumn("Hand") { (row: HandRow) in CardStrip(cards: row.heroCards) }.width(min: 90, ideal: 132, max: 150)
                    .customizationID(Column.hand.rawValue)
                TableColumn("Board") { (row: HandRow) in CardStrip(cards: row.board) }.width(min: 112, ideal: 114, max: 130)
                    .customizationID(Column.board.rawValue)
    }

    @TableColumnBuilder<HandRow, KeyPathComparator<HandRow>>
    private var actionColumns: some TableColumnContent<HandRow, KeyPathComparator<HandRow>> {
        TableColumn("Flop action") { (row: HandRow) in ActionLine(streets: row.streets, street: 0) }
            .width(min: 90, ideal: 210, max: 340).customizationID(Column.flop.rawValue)
        TableColumn("Turn action") { (row: HandRow) in ActionLine(streets: row.streets, street: 1) }
            .width(min: 90, ideal: 150, max: 320).customizationID(Column.turn.rawValue)
        TableColumn("River action") { (row: HandRow) in ActionLine(streets: row.streets, street: 2) }
            .width(min: 90, ideal: 150, max: 320).customizationID(Column.river.rawValue)
    }

    @TableColumnBuilder<HandRow, KeyPathComparator<HandRow>>
    private var heroColumns: some TableColumnContent<HandRow, KeyPathComparator<HandRow>> {
        TableColumn("Hero flop") { (row: HandRow) in ActionLine(streets: row.streets, street: 0, heroOnly: true) }
            .width(min: 80, ideal: 110, max: 220).customizationID(Column.heroFlop.rawValue).defaultVisibility(.hidden)
        TableColumn("Hero turn") { (row: HandRow) in ActionLine(streets: row.streets, street: 1, heroOnly: true) }
            .width(min: 80, ideal: 110, max: 220).customizationID(Column.heroTurn.rawValue).defaultVisibility(.hidden)
        TableColumn("Hero river") { (row: HandRow) in ActionLine(streets: row.streets, street: 2, heroOnly: true) }
            .width(min: 80, ideal: 110, max: 220).customizationID(Column.heroRiver.rawValue).defaultVisibility(.hidden)
    }

    @TableColumnBuilder<HandRow, KeyPathComparator<HandRow>>
    private var moneyColumns: some TableColumnContent<HandRow, KeyPathComparator<HandRow>> {
                TableColumn("Pot", value: \HandRow.potBB) { (row: HandRow) in Text("\(row.potBB.formatted()) bb").monospacedDigit() }
                    .width(68).customizationID(Column.pot.rawValue)
                TableColumn("Result", value: \HandRow.netBB) { (row: HandRow) in
                    Text("\(row.netBB > 0 ? "+" : "")\(row.netBB.formatted()) bb").monospacedDigit()
                        .foregroundStyle(row.netBB > 0 ? Theme.win : row.netBB < 0 ? Theme.loss : Theme.muted)
                }.width(76).customizationID(Column.result.rawValue)
    }

    @TableColumnBuilder<HandRow, KeyPathComparator<HandRow>>
    private var extraColumns: some TableColumnContent<HandRow, KeyPathComparator<HandRow>> {
                TableColumn("Tags") { (row: HandRow) in TagPicker(model: model, id: row.id, tags: row.tags, compact: true) }
                    .width(min: 80, ideal: 110, max: 200).customizationID(Column.tags.rawValue)
                TableColumn("Notes") { (row: HandRow) in NoteCell(model: model, id: row.id, note: row.notes) }
                    .width(min: 80, ideal: 140, max: 240).customizationID(Column.notes.rawValue)
                TableColumn("Stack", value: \HandRow.stackBB) { (row: HandRow) in Text("\(row.stackBB.formatted()) bb").monospacedDigit() }
                    .width(68).customizationID(Column.stack.rawValue).defaultVisibility(.hidden)
                TableColumn("Pot type") { (row: HandRow) in Text(words(row.potType)) }
                    .width(min: 80, ideal: 100).customizationID(Column.potType.rawValue).defaultVisibility(.hidden)
                TableColumn("Your actions") { (row: HandRow) in Text(row.line).monospaced() }
                    .width(min: 80, ideal: 120).customizationID(Column.line.rawValue).defaultVisibility(.hidden)
    }

    private func words(_ value: String) -> String {
        FilterWords.label(value)
    }
}
