import PuntedCore
import SwiftUI

/// One street's actions in a cell. You are always gold; everyone else is coloured by seat.
struct ActionLine: View {
    let streets: String
    let street: Int
    var heroOnly = false

    var body: some View {
        let moves = StreetLine.decode(streets)[street].filter { !heroOnly || $0.hero }
        if moves.isEmpty {
            Text("–").foregroundStyle(Theme.muted)
        } else {
            Text(line(moves)).font(.callout).lineLimit(1)
                .help(moves.map { "\($0.hero ? "You (\($0.position))" : $0.position): \($0.action)" }.joined(separator: "\n"))
        }
    }

    /// Poker shorthand, so a whole street fits in a cell. The tooltip spells it out.
    private func short(_ action: String) -> String {
        [("raise to ", "r"), ("bet ", "b"), ("check", "x"), ("call", "c"), ("fold", "f"), (" all-in", " ai")]
            .reduce(action) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    private func line(_ moves: [StreetLine.Move]) -> AttributedString {
        var out = AttributedString()
        for (i, move) in moves.enumerated() {
            if i > 0 {
                var gap = AttributedString(heroOnly ? " → " : "  ")
                gap.foregroundColor = Theme.muted
                out += gap
            }
            var part = AttributedString(heroOnly ? short(move.action) : "\(move.position) \(short(move.action))")
            part.foregroundColor = move.hero ? Theme.accent : Theme.seat(move.position)
            if move.hero { part.inlinePresentationIntent = .stronglyEmphasized }
            out += part
        }
        return out
    }
}
