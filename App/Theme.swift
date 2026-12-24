import PuntedCore
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// The web app's colours.
enum Theme {
    static let bg = Color(hex: 0x161b26)
    static let surface = Color(hex: 0x1e2533)
    static let raised = Color(hex: 0x283144)
    static let line = Color(hex: 0x36415a)
    static let text = Color(hex: 0xeef1f7)
    static let muted = Color(hex: 0xa3adc2)
    static let accent = Color(hex: 0xf2b84b)
    static let win = Color(hex: 0x4fc78a)
    static let loss = Color(hex: 0xf0736a)
    static let felt = Color(hex: 0x1d5a4c)
    static let feltEdge = Color(hex: 0x13453b)
    /// Four-colour deck: spades, hearts, diamonds, clubs.
    static let suits = [Color(hex: 0x1b2130), Color(hex: 0xd3302f), Color(hex: 0x1f62d0), Color(hex: 0x15803d)]
}

struct CardView: View {
    let card: String
    var width: CGFloat = 30

    var body: some View {
        if let c = Card(card) {
            VStack(spacing: -2) {
                Text(c.rank == 10 ? "10" : String(Card.rankChar(c.rank))).font(.system(size: width * 0.56, weight: .bold, design: .rounded))
                Text(["♠", "♥", "♦", "♣"][c.suit]).font(.system(size: width * 0.42))
            }
            .foregroundStyle(.white)
            .frame(width: width, height: width * 1.36)
            .background(Theme.suits[c.suit], in: RoundedRectangle(cornerRadius: width * 0.16))
            .overlay(RoundedRectangle(cornerRadius: width * 0.16).strokeBorder(.white.opacity(0.25)))
            .accessibilityLabel(card)
        }
    }
}

struct CardsView: View {
    let cards: [String]
    var width: CGFloat = 30
    var spacing: CGFloat = 2

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(Array(cards.enumerated()), id: \.offset) { CardView(card: $0.element, width: width) }
        }
    }
}
