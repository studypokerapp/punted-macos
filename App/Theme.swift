import AppKit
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
    /// A colour for each seat that isn't yours. Gold is kept for you.
    static func seat(_ position: String) -> Color {
        switch position {
        case "BTN", "BTN/SB": Color(hex: 0x6cb2ff)
        case "SB": Color(hex: 0xf48fc1)
        case "BB": Color(hex: 0xff8f7a)
        case "CO": Color(hex: 0x86d672)
        case "HJ": Color(hex: 0x4dd6ce)
        case "UTG": Color(hex: 0xb9a2f2)
        default: Color(hex: 0xc5cbd8)
        }
    }
    static let tagColors = [Color(hex: 0xff7b72), Color(hex: 0xffa657), Color(hex: 0xe7d35a), Color(hex: 0x6fd08c),
                            Color(hex: 0x4dd0c8), Color(hex: 0x6cb2ff), Color(hex: 0xb79cff), Color(hex: 0xf48fc1)]
    static let tagColorNames = ["Red", "Orange", "Yellow", "Green", "Teal", "Blue", "Purple", "Pink"]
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
        if ProcessInfo.processInfo.environment["X_TEXT"] != nil { Text(cards.joined(separator: " ")) } else {
        HStack(spacing: spacing) {
            ForEach(Array(cards.enumerated()), id: \.offset) { CardView(card: $0.element, width: width) }
        }
        }
    }
}

/// A row of cards as one picture, for the list: a view for every card makes scrolling stutter.
struct CardStrip: View {
    let cards: [String]

    var body: some View {
        if !cards.isEmpty {
            Image(nsImage: Self.image(cards)).accessibilityLabel(cards.joined(separator: " "))
        }
    }

    @MainActor private static let cache = NSCache<NSString, NSImage>()

    @MainActor private static func image(_ cards: [String]) -> NSImage {
        let key = cards.joined(separator: " ") as NSString
        if let made = cache.object(forKey: key) { return made }
        let found = cards.compactMap(Card.init)
        let size = NSSize(width: CGFloat(found.count) * 22 - 2, height: 27)
        let image = NSImage(size: size, flipped: true) { _ in
            for (i, card) in found.enumerated() {
                let frame = NSRect(x: CGFloat(i) * 22, y: 0, width: 20, height: 27)
                NSColor(Theme.suits[card.suit]).setFill()
                NSBezierPath(roundedRect: frame, xRadius: 3, yRadius: 3).fill()
                NSColor.white.withAlphaComponent(0.25).setStroke()
                NSBezierPath(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3).stroke()
                func draw(_ text: String, _ points: CGFloat, _ weight: NSFont.Weight, top: CGFloat) {
                    let system = NSFont.systemFont(ofSize: points, weight: weight)
                    let font = system.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: points) } ?? system
                    let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white])
                    string.draw(at: NSPoint(x: frame.midX - string.size().width / 2, y: top))
                }
                draw(card.rank == 10 ? "10" : String(Card.rankChar(card.rank)), 11.2, .bold, top: 1)
                draw(["♠", "♥", "♦", "♣"][card.suit], 8.4, .regular, top: 14)
            }
            return true
        }
        cache.setObject(image, forKey: key)
        return image
    }
}
