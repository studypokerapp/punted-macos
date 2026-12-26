public struct Statistics: Sendable {
    public struct Group: Sendable, Identifiable {
        public var id: String { name }
        public let name: String
        public let hands: Int
        public let netBB, vpip, pfr, threeBet, threeBetChances, cbet, cbetChances: Double
        public let sawFlop, showdowns, showdownsWon, aggressive, calls: Double

        /// Hands that made or lost chips, and how much.
        public let won, lost: Int
        public let wonBB, lostBB: Double

        /// Percentage, or nil when there was never a chance.
        private func share(_ part: Double, _ whole: Double) -> Double? { whole > 0 ? part / whole * 100 : nil }
        public var bbPer100: Double { hands > 0 ? netBB / Double(hands) * 100 : 0 }
        public var vpipPercent: Double? { share(vpip, Double(hands)) }
        public var pfrPercent: Double? { share(pfr, Double(hands)) }
        public var threeBetPercent: Double? { share(threeBet, threeBetChances) }
        public var cbetPercent: Double? { share(cbet, cbetChances) }
        public var wonPercent: Double? { share(Double(won), Double(hands)) }
        public var lostPercent: Double? { share(Double(lost), Double(hands)) }
        public var sawFlopPercent: Double? { share(sawFlop, Double(hands)) }
        /// Went to showdown, out of hands that saw the flop.
        public var showdownPercent: Double? { share(showdowns, sawFlop) }
        public var wonAtShowdownPercent: Double? { share(showdownsWon, showdowns) }
        public var aggressionFactor: Double? { calls > 0 ? aggressive / calls : nil }
    }

    public let total: Group
    public let positions: [Group]
    /// Running result in big blinds, oldest hand first.
    public let curve: [Double]
}
