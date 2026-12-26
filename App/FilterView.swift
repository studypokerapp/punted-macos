import PuntedCore
import PuntedStore
import SwiftUI

/// The filter popup. Changes apply straight away, so the counts are live.
struct FilterView: View {
    @Environment(AppModel.self) private var model
    @State private var tab = Tab.actions
    @State private var picking: String?

    enum Tab: String, CaseIterable {
        case actions = "Actions", hand = "Hand & board", result = "Pot, result & tags"

        var ids: [String] {
            switch self {
            case .actions: ["street", "pre", "flop", "turn", "river", "ip", "seats"]
            case .hand: ["cards", "suited", "shape", "players", "texture", "high", "flopHand", "turnHand", "riverHand"]
            case .result: ["won", "showdown", "pot", "potSize", "stack", "format", "days", "tags", "starred", "shared"]
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(14)
            ActiveFilters().padding(.horizontal, 14).padding(.bottom, 10)
            Picker("Section", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { tab in
                    let on = FilterWords.active(model.filter).filter { tab.ids.contains($0.id) }.count
                    Text(on == 0 ? tab.rawValue : "\(tab.rawValue) (\(on))").tag(tab)
                }
            }
            .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 14).padding(.bottom, 10)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch tab {
                    case .actions: actions
                    case .hand: handAndBoard
                    case .result: potAndResult
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }
            Divider()
            HStack {
                Button("Clear all") { model.filter = model.filter.cleared() }.disabled(model.filter.activeCount == 0)
                Spacer()
                Button("Statistics for these hands", systemImage: "chart.bar") { model.sheet = .statistics }
                Button("Done") { model.sheet = nil }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 760, height: 600)
    }

    private var header: some View {
        let won = model.rows.count { $0.netBB > 0 }
        let lost = model.rows.count { $0.netBB < 0 }
        let rate = model.rows.isEmpty ? "" : " (\((Double(lost) / Double(model.rows.count) * 100).formatted(.number.precision(.fractionLength(0...1))))%)"
        return HStack {
            Text("Filter \(model.filter.game?.label ?? "") hands").font(.title3.bold())
            Spacer()
            if model.isLoading { ProgressView().controlSize(.small) }
            Text("\(model.rows.count.formatted()) hands").monospacedDigit()
            Text("\(won.formatted()) won").foregroundStyle(Theme.win).monospacedDigit()
            Text("\(lost.formatted()) lost\(rate)").foregroundStyle(Theme.loss).monospacedDigit()
        }
    }

    // MARK: - Actions

    @ViewBuilder private var actions: some View {
        @Bindable var model = model
        let noFlop = model.filter.sawFlop == false
        line("Streets") {
            segmented($model.filter.sawFlop, [("Any", nil), ("Preflop only", false), ("Postflop only", true)])
            Text(noFlop ? "Hands that ended for you before the flop, so the flop, turn and river choices are off."
                 : "Postflop: you saw the flop.").font(.caption).foregroundStyle(Theme.muted)
        }
        line("Position") {
            segmented($model.filter.inPosition, [("Any", nil), ("In position", true), ("Out of position", false)]).disabled(noFlop)
            Text("In position: you act last after the flop.").font(.caption).foregroundStyle(Theme.muted)
        }
        if !model.seats.isEmpty { many("Seat", model.seats, $model.filter.seats, words: { $0 }) }
        many("Preflop", HeroLine.preflopActions, $model.filter.preflopActions)
        Divider()
        HStack(alignment: .top, spacing: 36) {
            grid("Any time", ["check", "bet", "cbet", "call", "raise", "fold"])
            grid("Sequences", ["check_call", "check_raise", "check_fold", "bet_call", "bet_fold", "call_check_raise", "fold_check_raise"])
        }
        .disabled(noFlop)
        Text("Ticks in the same column mean any of them. Ticks in different columns must all match.")
            .font(.caption).foregroundStyle(Theme.muted)
    }

    /// One row for each action, one column for each street.
    private func grid(_ title: String, _ actions: [String]) -> some View {
        @Bindable var model = model
        let streets = [("Flop", $model.filter.flopActions), ("Turn", $model.filter.turnActions), ("River", $model.filter.riverActions)]
        return Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 6) {
            GridRow {
                Text(title).font(.headline)
                ForEach(streets, id: \.0) { Text($0.0).font(.caption).foregroundStyle(Theme.muted).gridColumnAlignment(.center) }
            }
            ForEach(actions, id: \.self) { action in
                GridRow {
                    Text(FilterWords.label(action))
                    ForEach(streets, id: \.0) { name, selected in
                        if action == "cbet" && name != "Flop" {
                            Text("")
                        } else {
                            Toggle("\(name), \(FilterWords.label(action))", isOn: member(action, selected))
                                .toggleStyle(.checkbox).labelsHidden()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Hand and board

    @ViewBuilder private var handAndBoard: some View {
        @Bindable var model = model
        let holdem = model.filter.game == .holdem
        line("Hole cards") {
            TextField("Hole cards", text: $model.filter.heroCards, prompt: Text(holdem ? "e.g. AK" : "e.g. AAKK"))
                .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 140)
        }
        if !holdem {
            many("Suitedness", ["double_suited", "single_suited", "trip_suited", "mono_suited", "rainbow"], $model.filter.suitedness)
            many("Hand shape", ["aces", "kings", "one_pair", "double_paired", "trips_in_hand", "rundown", "gapped_rundown", "broadway", "suited_ace"], $model.filter.shapes)
        }
        Divider()
        many("Flop players", ["heads_up", "multiway"], $model.filter.flopTypes)
        many("Flop suits", ["monotone", "two_tone", "rainbow"], $model.filter.textures)
        many("Flop high card", ["A", "K", "Q", "J", "T", "9", "8", "7", "6", "5", "4", "3", "2"], $model.filter.highCards)
        Divider()
        line("Your hand") {
            strength("Flop", $model.filter.flopStrength, river: false)
            strength("Turn", $model.filter.turnStrength, river: false)
            strength("River", $model.filter.riverStrength, river: true)
        }
        .disabled(model.filter.sawFlop == false)
    }

    /// A list that stays open while you tick several things.
    private func strength(_ street: String, _ selected: Binding<Set<String>>, river: Bool) -> some View {
        let options = HandFilter.strengths(model.filter.game, river: river)
        let value = selected.wrappedValue.isEmpty ? "Any"
            : selected.wrappedValue.count == 1 ? FilterWords.label(selected.wrappedValue.first!) : "\(selected.wrappedValue.count) selected"
        return Button("\(street): \(value)") { picking = street }
            .popover(isPresented: Binding(get: { picking == street }, set: { if !$0 { picking = nil } }), arrowEdge: .bottom) {
                HStack(alignment: .top, spacing: 24) {
                    ForEach([("Made hands", options.made), ("Draws", options.draws), ("Low", options.lows)], id: \.0) { title, list in
                        if !list.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(title).font(.headline)
                                ForEach(list, id: \.self) { Toggle(FilterWords.label($0), isOn: member($0, selected)).toggleStyle(.checkbox) }
                            }
                            .fixedSize()
                        }
                    }
                }
                .padding(14)
            }
    }

    // MARK: - Pot, result and tags

    @ViewBuilder private var potAndResult: some View {
        @Bindable var model = model
        line("Result") {
            segmented($model.filter.heroWon, [("Any", nil), ("Won", true), ("Lost", false)])
            Text("To see how often you lose, leave this on Any.").font(.caption).foregroundStyle(Theme.muted)
        }
        line("Showdown") { segmented($model.filter.showdown, [("Any", nil), ("Yes", true), ("No", false)]) }
        many("Pot type", ["limped", "single_raised", "3bet", "4bet_plus"], $model.filter.potTypes)
        many("Extra money", Extra.all, $model.filter.extras)
        range("Pot (bb)", $model.filter.potMin, $model.filter.potMax)
        range("Stack (bb)", $model.filter.stackMin, $model.filter.stackMax)
        line("Format") { segmented($model.filter.format, [("Any", nil), ("Cash", "cash"), ("Tournament", "tournament")]) }
        line("Played") { segmented($model.filter.withinDays, [("Any time", nil), ("24 hours", 1), ("Week", 7), ("Month", 30)]) }
        Divider()
        if model.tags.isEmpty {
            line("Tags") { Text("No tags yet. Right-click a hand and choose Add tag.").foregroundStyle(Theme.muted) }
        } else {
            many("Tags", model.tags, $model.filter.tags, words: { $0 }, dot: model.tagColor)
        }
    }

    // MARK: - Pieces

    private func line(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).frame(width: 100, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
    }

    /// Chips; a hand matches if it has any of the ones switched on.
    private func many(_ title: String, _ options: [String], _ selected: Binding<Set<String>>,
                      words: @escaping (String) -> String = FilterWords.label, dot: ((String) -> Color)? = nil) -> some View {
        line(title) {
            Flow(spacing: 5) {
                ForEach(options, id: \.self) { option in
                    Toggle(isOn: member(option, selected)) {
                        HStack(spacing: 5) {
                            if let dot { TagDot(color: dot(option)) }
                            Text(words(option))
                        }
                    }
                    .toggleStyle(ChipStyle())
                }
            }
        }
    }

    private func member(_ option: String, _ selected: Binding<Set<String>>) -> Binding<Bool> {
        Binding(get: { selected.wrappedValue.contains(option) },
                set: { if $0 { selected.wrappedValue.insert(option) } else { selected.wrappedValue.remove(option) } })
    }

    private func range(_ title: String, _ low: Binding<Double?>, _ high: Binding<Double?>) -> some View {
        line(title) {
            ForEach([("min", low), ("max", high)], id: \.0) { name, value in
                TextField(name, value: value, format: .number, prompt: Text(name))
                    .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 70)
            }
        }
    }

    private func segmented<V: Hashable>(_ value: Binding<V?>, _ options: [(String, V?)]) -> some View {
        Picker("", selection: value) {
            ForEach(options, id: \.0) { Text($0.0).tag($0.1) }
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
    }
}

/// Solid gold when on, plain when off, so what is selected is obvious.
struct ChipStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
                .font(.callout.weight(configuration.isOn ? .semibold : .regular))
                .foregroundStyle(configuration.isOn ? Theme.bg : Theme.text)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(configuration.isOn ? Theme.accent : Theme.raised, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// Every filter that is on, each removable with one click.
struct ActiveFilters: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let active = FilterWords.active(model.filter)
        Group {
            if active.isEmpty {
                Text("No filters. Showing all \(model.filter.game?.label ?? "") hands.").foregroundStyle(Theme.muted)
            } else {
                Flow(spacing: 5) {
                    ForEach(active) { item in
                        Button {
                            var next = model.filter
                            item.clear(&next)
                            model.filter = next
                        } label: {
                            HStack(spacing: 5) {
                                Text(item.label).lineLimit(1)
                                Image(systemName: "xmark").font(.caption2.bold())
                            }
                            .font(.callout).foregroundStyle(Theme.accent)
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.7)))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain).help("Remove this filter")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Lays chips out left to right, wrapping onto new lines.
struct Flow: Layout {
    var spacing: CGFloat

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (points, CGSize(width: widest, height: y + rowHeight))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? .infinity, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, arrange(bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }
}
