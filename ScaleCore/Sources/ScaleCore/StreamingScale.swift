import Foundation

/// A reading in the scale's own unit, already decoded.
public struct ScaleReading: Equatable, Sendable {
    public var weight: Double
    public var flow: Double?
    public var elapsedSeconds: UInt16?
    public var overloaded: Bool

    public init(weight: Double, flow: Double? = nil, elapsedSeconds: UInt16? = nil, overloaded: Bool = false) {
        self.weight = weight
        self.flow = flow
        self.elapsedSeconds = elapsedSeconds
        self.overloaded = overloaded
    }
}

/// Bluetooth identifiers a scale uses for readings and commands.
public struct ScaleLink: Equatable, Sendable {
    public let service: String
    public let readings: String
    public let commands: String
}

public enum ScaleBrand: String, CaseIterable, Sendable {
    case timemore, bookoo, acaia

    public var links: [ScaleLink] {
        switch self {
        case .timemore: [ScaleLink(service: "FFF0", readings: "FFF1", commands: "FFF2")]
        case .bookoo: [ScaleLink(service: "0FFE", readings: "FF11", commands: "FF12")]
        case .acaia: [
            ScaleLink(service: "1820", readings: "2A80", commands: "2A80"),
            ScaleLink(service: "49535343-FE7D-4AE5-8FA9-9FAFD205E455",
                      readings: "49535343-1E4D-4BD9-BA61-23C647249616",
                      commands: "49535343-8841-43F4-A8D4-ECBE34729BB3"),
            ScaleLink(service: "0000FE40-CC7A-482A-984A-7F2ED5B3E58F",
                      readings: "0000FE42-8E22-4541-9D4C-21EDAE82ED19",
                      commands: "0000FE41-8E22-4541-9D4C-21EDAE82ED19")
        ]
        }
    }

    /// Identifies a scale from what it advertises, or nil for anything else.
    public static func recognize(name: String?, services: [String]) -> ScaleBrand? {
        if let name {
            if AcaiaModel(name: name) != nil { return .acaia }
            if name.asciiUppercased.hasPrefix("BOOKOO_SC") { return .bookoo }
        }
        let services = services.map(\.asciiUppercased)
        if services.contains("FFF0") { return .timemore }
        if services.contains("0FFE") { return .bookoo }
        return nil
    }

    /// The driver for a scale that streams without acknowledging commands.
    /// Timemore scales acknowledge, and are handled by `ScaleProtocol`.
    public func streamingScale(name: String) -> (any StreamingScale)? {
        switch self {
        case .timemore: nil
        case .bookoo: BookooScale()
        case .acaia: AcaiaModel(name: name).map { AcaiaScale(model: $0, name: name) }
        }
    }
}

/// A scale that sends readings on its own and never confirms a command. What a
/// command did shows only in the readings that follow.
public protocol StreamingScale: Sendable {
    var hasTimer: Bool { get }
    /// False when start is ignored until a paused timer is reset.
    var resumesPausedTimer: Bool { get }
    var rejectedPackets: Int { get }

    mutating func receive(_ data: Data, at time: TimeInterval) -> [ScaleEvent]
    /// Setup and keep-alive messages due now. Call when readings are first
    /// enabled and then a few times a second.
    mutating func upkeep(at time: TimeInterval) -> [Data]
    mutating func data(for control: ScaleControl) -> Data?
}

/// Works out whether a timer runs from the values it shows.
struct TimerObserver: Sendable {
    private var value: Double?
    private var changedAt: TimeInterval = 0
    private(set) var state: ScaleTimerState?

    mutating func observe(_ seconds: Double, at time: TimeInterval) -> ScaleTimerState? {
        defer { value = seconds }
        guard let value else { changedAt = time; return state }
        if seconds > value {
            changedAt = time
            state = .running
        } else if seconds < value {
            changedAt = time
            // Going back means a reset. It may already be counting again.
            state = seconds < 1 ? .reset : state
        } else if time - changedAt >= 1.2 {
            // Some scales leave a few tenths showing after a reset.
            state = seconds < 1 ? .reset : .paused
        }
        return state
    }
}

extension String {
    /// Names are compared by ASCII letters only, whatever the phone's language.
    var asciiUppercased: String {
        String(String.UnicodeScalarView(unicodeScalars.map {
            ("a"..."z").contains($0) ? Unicode.Scalar($0.value - 32)! : $0
        }))
    }
}
