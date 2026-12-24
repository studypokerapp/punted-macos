import PuntedCore
import SwiftUI

/// The felt: seats around an ellipse with hero at the bottom.
struct PokerTableView: View {
    let replay: Replay
    let step: Int
    let amounts: Amounts

    var body: some View {
        GeometryReader { geo in
            felt(geo.size, replay.state(at: step)).foregroundStyle(Theme.text)
        }
    }

    private var seated: [Player] {
        let players = replay.hand.players
        let heroAt = max(0, players.firstIndex(where: \.isHero) ?? 0)
        return Array(players[heroAt...]) + Array(players[..<heroAt])
    }

    private func point(_ i: Int, _ size: CGSize, _ rx: Double, _ ry: Double) -> CGPoint {
        let angle: Double = (90 + Double(i) * 360 / Double(seated.count)) * Double.pi / 180
        let x: Double = Double(size.width) * (0.5 + rx * cos(angle))
        let y: Double = Double(size.height) * (0.5 + ry * sin(angle))
        return CGPoint(x: x, y: y)
    }

    private func felt(_ size: CGSize, _ state: Replay.State) -> some View {
        let scale: CGFloat = min(size.width / 860, size.height / 540)
        let players = seated
        return ZStack {
            Ellipse().fill(Theme.felt)
                .overlay(Ellipse().strokeBorder(Theme.feltEdge, lineWidth: 14 * scale))
                .frame(width: size.width * 0.78, height: size.height * 0.66)
                .position(x: size.width / 2, y: size.height / 2)
            board(state, scale).position(x: size.width / 2, y: size.height / 2)
            ForEach(players.indices, id: \.self) { i in
                seat(players[i], state, scale).position(point(i, size, 0.41, 0.39))
                if let bet = state.bets[players[i].name] {
                    chip(bet, scale).position(point(i, size, 0.265, 0.235))
                }
            }
        }
    }

    private func chip(_ bet: Double, _ scale: CGFloat) -> some View {
        Text(amounts.text(bet))
            .font(.system(size: 12 * scale, weight: .semibold)).monospacedDigit()
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Color.black.opacity(0.45), in: Capsule())
    }

    private func board(_ state: Replay.State, _ scale: CGFloat) -> some View {
        VStack(spacing: 6 * scale) {
            CardsView(cards: state.board, width: 40 * scale, spacing: 4)
            ForEach(state.runouts, id: \.label) { run in
                HStack {
                    Text(run.label).font(.system(size: 11 * scale))
                    CardsView(cards: Array(state.board.prefix(max(0, 5 - run.cards.count))) + run.cards, width: 30 * scale)
                }
            }
            Text("\(replay.isRake(at: step, state) ? "Rake" : "Pot"): \(amounts.text(state.pot))")
                .font(.system(size: 15 * scale, weight: .semibold))
        }
    }

    private func seat(_ player: Player, _ state: Replay.State, _ scale: CGFloat) -> some View {
        let hand = replay.hand
        let count = hand.gameType.holeCards
        let held = player.isHero ? hand.heroCards : state.shown[player.name]
        let folded = state.folded.contains(player.name)
        let width = (count > 4 ? 27 : 31) * scale
        // Overlap so that five and six cards still fit between seats.
        let spacing = count > 2 ? -width * (count > 5 ? 0.26 : count > 4 ? 0.18 : 0.14) : 3

        return VStack(spacing: 2) {
            HStack(spacing: spacing) {
                if let held {
                    ForEach(Array(held.enumerated()), id: \.offset) { CardView(card: $0.element, width: width) }
                } else if !folded && step > 0 {
                    ForEach(0..<count, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: width * 0.16).fill(Theme.raised)
                            .overlay(RoundedRectangle(cornerRadius: width * 0.16).strokeBorder(Theme.accent.opacity(0.5)))
                            .frame(width: width, height: width * 1.36)
                    }
                }
            }
            .frame(height: width * 1.36)

            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    if player.seat == hand.buttonSeat {
                        Text("D").font(.system(size: 9 * scale, weight: .black)).foregroundStyle(.black)
                            .frame(width: 14 * scale, height: 14 * scale).background(Theme.accent, in: Circle())
                    }
                    Text(player.name).font(.system(size: 12 * scale, weight: .semibold)).lineLimit(1)
                }
                Text(detailLine(player, state))
                    .font(.system(size: 11 * scale)).foregroundStyle(Theme.muted).monospacedDigit()
            }
            .frame(width: 124 * scale).padding(.vertical, 3)
            .background(player.isHero ? Theme.raised : Theme.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(state.actor == player.name ? Theme.accent : Theme.line, lineWidth: state.actor == player.name ? 2 : 1))

            Text(folded ? "" : bubble(state.last[player.name]))
                .font(.system(size: 11 * scale, weight: .medium)).foregroundStyle(Theme.accent).frame(height: 14 * scale)
        }
        .opacity(folded ? 0.4 : 1)
    }

    /// Shared hands name players by position, so don't print it twice.
    private func detailLine(_ player: Player, _ state: Replay.State) -> String {
        let stack = amounts.text(max(0, state.stacks[player.name] ?? 0))
        guard let position = replay.positions[player.name], position != player.name else { return stack }
        return "\(position) · \(stack)"
    }

    private func bubble(_ action: Action?) -> String {
        guard let action else { return "" }
        let amount = amounts.text(action.amount ?? 0)
        let allin = action.allin == true ? " (all-in)" : ""
        return switch action.type {
        case .check: "checks"
        case .call: "calls \(amount)\(allin)"
        case .bet: "bets \(amount)\(allin)"
        case .raise: "raises to \(amount)\(allin)"
        case .collected: "wins \(amount)"
        case .cashoutReceived: "cashes out \(amount)"
        case .uncalledReturn: "\(amount) returned"
        default: ""
        }
    }
}
