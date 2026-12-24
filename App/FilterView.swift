import PuntedCore
import PuntedStore
import SwiftUI

struct FilterView: View {
    @Environment(AppModel.self) private var model

    private static let strengths = ["nuts", "straight_flush", "quads", "full_house", "nut_flush", "flush", "nut_straight", "straight",
        "top_set", "set", "trips", "top_two", "two_pair", "overpair", "top_pair_top_kicker", "top_pair_good_kicker",
        "top_pair_weak_kicker", "underpair", "second_pair", "third_pair_or_worse", "board_pair_no_kicker", "no_pair",
        "combo_draw", "big_wrap", "wrap", "oesd", "gutshot", "nut_straight_draw", "nut_flush_draw", "flush_draw",
        "nut_flush_blocker", "low", "nut_low", "low_draw", "nut_low_draw"]

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                TextField("Hole cards", text: $model.filter.heroCards, prompt: Text("e.g. AAKK"))
                Picker("Format", selection: $model.filter.format) {
                    Text("Any").tag(String?.none)
                    Text("Cash").tag(String?.some("cash"))
                    Text("Tournament").tag(String?.some("tournament"))
                }
                Picker("Played", selection: $model.filter.withinDays) {
                    Text("Any time").tag(Int?.none)
                    Text("Last 24 hours").tag(Int?.some(1))
                    Text("Last week").tag(Int?.some(7))
                    Text("Last month").tag(Int?.some(30))
                }
                range("Pot (bb)", $model.filter.potMin, $model.filter.potMax)
                range("Stack (bb)", $model.filter.stackMin, $model.filter.stackMax)
                choice("Result", $model.filter.heroWon, "Won", "Lost")
                choice("Showdown", $model.filter.showdown, "Yes", "No")
            }
            Section {
                many("Pot type", ["limped", "single_raised", "3bet", "4bet_plus"], $model.filter.potTypes)
                many("Flop players", ["heads_up", "multiway"], $model.filter.flopTypes)
                many("Flop suits", ["monotone", "two_tone", "rainbow"], $model.filter.textures)
                many("Flop high card", ["A", "K", "Q", "J", "T", "9", "8", "7", "6", "5", "4", "3", "2"], $model.filter.highCards)
                many("Suitedness", ["double_suited", "single_suited", "trip_suited", "mono_suited", "rainbow"], $model.filter.suitedness)
                many("Hand shape", ["aces", "kings", "one_pair", "double_paired", "trips_in_hand", "rundown", "gapped_rundown", "broadway", "suited_ace"], $model.filter.shapes)
                many("On the flop", Self.strengths, $model.filter.flopStrength)
                many("On the turn", Self.strengths, $model.filter.turnStrength)
                many("On the river", Self.strengths, $model.filter.riverStrength)
            }
            Section { Button("Clear all filters") { model.filter = HandFilter() } }
        }
        .formStyle(.grouped)
    }

    private func range(_ title: String, _ low: Binding<Double?>, _ high: Binding<Double?>) -> some View {
        HStack {
            Text(title)
            Spacer()
            ForEach([("min", low), ("max", high)], id: \.0) { name, value in
                TextField(name, value: value, format: .number, prompt: Text(name))
                    .labelsHidden().textFieldStyle(.roundedBorder).frame(width: 58)
            }
        }
    }

    private func choice(_ title: String, _ value: Binding<Bool?>, _ yes: String, _ no: String) -> some View {
        Picker(title, selection: value) {
            Text("Any").tag(Bool?.none)
            Text(yes).tag(Bool?.some(true))
            Text(no).tag(Bool?.some(false))
        }
    }

    private func many(_ title: String, _ options: [String], _ selected: Binding<Set<String>>) -> some View {
        LabeledContent(title) {
            Menu(selected.wrappedValue.isEmpty ? "Any" : selected.wrappedValue.map(Self.words).sorted().joined(separator: ", ")) {
                ForEach(options, id: \.self) { option in
                    Toggle(Self.words(option), isOn: Binding(
                        get: { selected.wrappedValue.contains(option) },
                        set: { if $0 { selected.wrappedValue.insert(option) } else { selected.wrappedValue.remove(option) } }))
                }
            }
        }
    }

    private static func words(_ value: String) -> String { value.count == 1 ? value : value.replacingOccurrences(of: "_", with: " ") }
}
