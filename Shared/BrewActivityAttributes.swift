#if os(iOS)
import ActivityKit
import Foundation

nonisolated struct BrewActivityAttributes: ActivityAttributes {
    nonisolated struct ContentState: Codable, Hashable {
        var weight: Double?
        var isOunces: Bool
        var ratio: Double?
        var elapsed: Int?
        /// Set while the scale's timer runs, so the system can count on its own
        /// between updates.
        var startedAt: Date?

        var weightText: String {
            guard let weight else { return "—" }
            return weight.formatted(.number.precision(.fractionLength(isOunces ? 2 : 1)))
        }
        var unitText: String { isOunces ? "oz" : "g" }
        var ratioText: String? {
            ratio.map { "1 : " + $0.formatted(.number.precision(.fractionLength(2))) }
        }
        var elapsedText: String {
            guard let elapsed else { return "—:—" }
            return String(format: "%d:%02d", elapsed / 60, elapsed % 60)
        }
    }
}
#endif
