import Foundation

public enum SavedWeightError: Error { case invalidName, invalidWeight }

public struct SavedWeight: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let name: String
    public let grams: Double

    public init(id: UUID = UUID(), name: String, grams: Double) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 40,
              trimmed.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else {
            throw SavedWeightError.invalidName
        }
        guard grams.isFinite, (0.1...2000).contains(grams) else { throw SavedWeightError.invalidWeight }
        self.id = id
        self.name = trimmed
        self.grams = grams
    }

    private enum CodingKeys: String, CodingKey { case id, name, grams }
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: values.decode(UUID.self, forKey: .id),
                      name: values.decode(String.self, forKey: .name),
                      grams: values.decode(Double.self, forKey: .grams))
    }
}

/// A saved vessel mass is an app offset, never an arbitrary BLE tare value.
/// The applied value is deliberately transient; the library alone persists.
public struct VesselTare: Sendable {
    public private(set) var applied: SavedWeight?
    public private(set) var hardwareTarePending = false

    public init() {}
    public mutating func apply(_ weight: SavedWeight) { applied = weight }
    public mutating func clear() { self = VesselTare() }
    public mutating func beginHardwareTare() { hardwareTarePending = true }
    public mutating func finishHardwareTare(succeeded: Bool, outcomeKnown: Bool = true) {
        hardwareTarePending = false
        if succeeded || !outcomeKnown { applied = nil }
    }
    public func netGrams(gross: Double) -> Double? {
        guard gross.isFinite, !hardwareTarePending else { return nil }
        return gross - (applied?.grams ?? 0)
    }
}
