import Foundation
import PuntedCore

/// Everything the library can be narrowed by. Codable so it can be saved as a view.
public struct HandFilter: Codable, Equatable, Sendable {
    public enum Sort: String, Codable, CaseIterable, Sendable { case date = "played_at", pot = "pot_bb", stack = "stack_bb", result = "hero_net_bb" }

    public var game: Game?
    public var format: String?
    public var potMin: Double?
    public var potMax: Double?
    public var stackMin: Double?
    public var stackMax: Double?
    public var heroCards = ""
    public var withinDays: Int?
    public var starredOnly = false
    public var sharedOnly = false
    public var tags: Set<String> = []
    public var potTypes: Set<String> = []
    public var flopTypes: Set<String> = []
    public var textures: Set<String> = []
    public var highCards: Set<String> = []
    public var suitedness: Set<String> = []
    public var shapes: Set<String> = []
    public var flopStrength: Set<String> = []
    public var turnStrength: Set<String> = []
    public var riverStrength: Set<String> = []
    public var showdown: Bool?
    public var heroWon: Bool?
    public var sort = Sort.date
    public var ascending = false

    public init() {}

    func sql(now: Date = Date()) -> (where: String, values: [Any?]) {
        var parts: [String] = []
        var values: [Any?] = []
        func add(_ clause: String, _ value: Any?...) { parts.append(clause); values += value }
        func anyOf(_ column: String, _ set: Set<String>) {
            guard !set.isEmpty else { return }
            parts.append("\(column) IN (\(set.map { _ in "?" }.joined(separator: ",")))")
            values += set.sorted()
        }
        func label(_ kind: String, _ set: Set<String>) {
            guard !set.isEmpty else { return }
            parts.append("id IN (SELECT hand FROM hand_label WHERE kind = '\(kind)' AND value IN (\(set.map { _ in "?" }.joined(separator: ","))))")
            values += set.sorted()
        }

        if let game { add("game = ?", game.rawValue) }
        if let format { add("format = ?", format) }
        if let potMin { add("pot_bb >= ?", potMin) }
        if let potMax { add("pot_bb <= ?", potMax) }
        if let stackMin { add("stack_bb >= ?", stackMin) }
        if let stackMax { add("stack_bb <= ?", stackMax) }

        // Ranks only need to appear in order: "AA" finds every hand with two aces.
        let typed = heroCards.uppercased().replacingOccurrences(of: "10", with: "T").filter { "23456789TJQKA".contains($0) }
        if !typed.isEmpty && typed.count <= 6 {
            let order = "23456789TJQKA"
            let sorted = typed.sorted { order.firstIndex(of: $0)! > order.firstIndex(of: $1)! }
            add("rank_key LIKE ?", "%" + sorted.map(String.init).joined(separator: "%") + "%")
        }
        if let withinDays {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy/MM/dd HH:mm:ss"
            add("played_at >= ?", f.string(from: now.addingTimeInterval(-Double(withinDays) * 86400)))
        }
        if starredOnly { add("starred = 1") }
        if sharedOnly { add("source = 'shared'") }
        if !tags.isEmpty {
            parts.append("id IN (SELECT hand FROM hand_tag WHERE tag IN (\(tags.map { _ in "?" }.joined(separator: ","))))")
            values += tags.sorted()
        }
        anyOf("pot_type", potTypes)
        anyOf("flop_type", flopTypes)
        anyOf("flop_texture", textures)
        anyOf("flop_high", highCards)
        anyOf("suitedness", suitedness)
        label("shape", shapes)
        label("flop", flopStrength)
        label("turn", turnStrength)
        label("river", riverStrength)
        if let showdown { add("showdown = ?", showdown) }
        if let heroWon { add("hero_won = ?", heroWon) }
        return (parts.isEmpty ? "" : "WHERE " + parts.joined(separator: " AND "), values)
    }
}
