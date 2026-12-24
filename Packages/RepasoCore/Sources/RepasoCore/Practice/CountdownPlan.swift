import Foundation

/// The countdown before a take: a number each second, the last four also spoken "5, 6, 7, 8", then "Go" at zero.
public struct CountdownPlan: Sendable, Equatable {
    public struct Tick: Sendable, Equatable {
        /// Seconds left: counts down from the length to 0.
        public let second: Int
        public let shows: String
        public let says: String?

        public init(second: Int, shows: String, says: String?) {
            self.second = second
            self.shows = shows
            self.says = says
        }
    }

    public static let choices = [5, 10, 15, 20]
    public static let defaultSeconds = 10
    static let count = ["8", "7", "6", "5"]   // said at 1, 2, 3, 4 seconds left

    public let seconds: Int
    public let ticks: [Tick]

    public init(seconds: Int) {
        let length = max(0, seconds)
        self.seconds = length
        ticks = (0...length).reversed().map { second in
            if second == 0 { return Tick(second: 0, shows: "Go", says: "Go") }
            let says = second <= Self.count.count ? Self.count[second - 1] : nil
            return Tick(second: second, shows: String(second), says: says)
        }
    }
}
