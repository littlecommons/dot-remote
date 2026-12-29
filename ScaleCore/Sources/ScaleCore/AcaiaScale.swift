import Foundation

/// Models told apart by the start of their Bluetooth name.
public enum AcaiaModel: String, Sendable {
    case cinco, cosmo, lunar, onyx, pearl, pearlS = "pearl_s", pyxis, pyxis2 = "pyxis_2", umbra
    case pearlOrLunar = "pearl_or_lunar"
    /// A supported scale whose name does not say which one.
    case other

    private static let prefixes: [(String, AcaiaModel)] = [
        ("ACAIAL", .lunar), ("ACAIAM-O", .onyx), ("ACAIAP", .pearl), ("ACAIAS", .other), ("ACAIAS-P", .pyxis2),
        ("CINCO", .cinco), ("COSMO", .cosmo), ("INFOS", .pearlOrLunar), ("LUNAR-", .lunar), ("PEARL", .pearl),
        ("PEARLS", .pearlS), ("PROCHBT", .pearlOrLunar), ("PYXIS", .pyxis), ("UMBRA", .umbra)
    ]

    public init?(name: String) {
        let name = Array(name.asciiUppercased.unicodeScalars)
        let matches = Self.prefixes.filter { name.starts(with: Array($0.0.unicodeScalars)) }
        guard let longest = matches.max(by: { $0.0.count < $1.0.count }) else { return nil }
        self = longest.1
    }

    var hasTimer: Bool { self != .umbra && self != .other }
    var timerItemLength: Int { self == .onyx ? 4 : 3 }
    var unitOffset: Int? {
        switch self {
        case .onyx: nil
        case .cosmo, .pyxis2, .umbra, .other: 4
        default: 2
        }
    }
    /// These send a decimal places byte that is not correct.
    var takesDecimalsFromUnit: Bool { self == .cinco || self == .pyxis }
}

struct AcaiaFrame: Equatable, Sendable {
    let type: UInt8
    let payload: [UInt8]

    static func checksum(_ payload: [UInt8]) -> [UInt8] {
        var sums: [UInt8] = [0, 0]
        for (index, byte) in payload.enumerated() { sums[index % 2] &+= byte }
        return sums
    }

    var data: Data { Data([0xEF, 0xDD, type] + payload + Self.checksum(payload)) }
}

/// Finds frames in the stream of notification bytes.
struct AcaiaStream: Sendable {
    enum Failure: String, Error { case checksum, length }
    private var buffer: [UInt8] = []

    mutating func receive(_ data: Data) -> [Result<AcaiaFrame, Failure>] {
        buffer.append(contentsOf: data)
        var results: [Result<AcaiaFrame, Failure>] = []
        while true {
            guard let start = buffer.indices.dropLast().first(where: { buffer[$0] == 0xEF && buffer[$0 + 1] == 0xDD }) else {
                buffer = buffer.last == 0xEF ? [0xEF] : []
                return results
            }
            buffer.removeFirst(start)
            guard buffer.count >= 4 else {
                if buffer.count == 3, ![0x08, 0x0C, 0x0D].contains(buffer[2]) { buffer.removeFirst(2); continue }
                return results
            }
            let type = buffer[2]
            let length: Int
            switch type {
            case 0x0D: length = 2
            case 0x08, 0x0C:
                length = Int(buffer[3])
                guard length > 0 else { results.append(.failure(.length)); buffer.removeFirst(2); continue }
            default: buffer.removeFirst(2); continue
            }
            guard buffer.count >= length + 5 else { return results }
            let payload = Array(buffer[3..<(3 + length)])
            guard AcaiaFrame.checksum(payload) == Array(buffer[(3 + length)..<(5 + length)]) else {
                results.append(.failure(.checksum))
                buffer.removeFirst(2)
                continue
            }
            results.append(.success(AcaiaFrame(type: type, payload: payload)))
            buffer.removeFirst(length + 5)
        }
    }
}

enum AcaiaItem: Equatable, Sendable {
    case weight(raw: UInt32, decimals: Int, stable: Bool, negative: Bool)
    case timer(minutes: Int, seconds: Int, tenths: Int, state: ScaleTimerState?)
    case battery(Int)

    static func items(in payload: [UInt8], timerLength: Int) -> [AcaiaItem] {
        var items: [AcaiaItem] = []
        var rest = payload.dropFirst()
        while let id = rest.popFirst() {
            let length: Int
            switch id {
            case 0x05: length = 6
            case 0x06, 0x08: length = 1
            case 0x07: length = timerLength
            case 0x0B: length = 2
            default: return items
            }
            guard rest.count >= length else { return items }
            let d = Array(rest.prefix(length))
            rest = rest.dropFirst(length)
            switch id {
            case 0x05:
                guard d[4] <= 5 else { return items }
                let raw = UInt32(d[0]) | UInt32(d[1]) << 8 | UInt32(d[2]) << 16 | UInt32(d[3]) << 24
                items.append(.weight(raw: raw, decimals: Int(d[4]), stable: d[5] & 1 == 0, negative: d[5] & 2 != 0))
            case 0x06: items.append(.battery(Int(d[0])))
            case 0x07:
                let state: ScaleTimerState? = d.count < 4 ? nil : [0: .reset, 1: .running, 2: .paused][d[3]]
                items.append(.timer(minutes: Int(d[0]), seconds: Int(d[1]), tenths: Int(d[2]), state: state))
            default: break
            }
        }
        return items
    }
}

struct AcaiaStatus: Equatable, Sendable {
    let battery: Int?
    let unit: WeightUnit?

    init(payload: [UInt8], unitOffset: Int?) {
        battery = payload.count > 1 ? Int(payload[1] & 0x7F) : nil
        unit = unitOffset.flatMap { payload.count > $0 ? ([1, 5].contains(payload[$0] & 0x7F) ? .ounces : .grams) : nil }
    }
}

/// acaia scales, from the Acaia Open Protocol (Acaia Corp., CC BY 4.0):
/// https://github.com/acaia/AcaiaSDK/tree/main/protocol
/// Its warning applies: send only the commands that document lists.
public struct AcaiaScale: StreamingScale {
    public var hasTimer: Bool { model.hasTimer }
    public let resumesPausedTimer = false
    public private(set) var rejectedPackets = 0
    private let model: AcaiaModel
    private let needsHeartbeat: Bool
    private var stream = AcaiaStream()
    private var timer = TimerObserver()
    private var elapsed: UInt16?
    private var statusUnit: WeightUnit = .grams
    private var timerCommands: UInt8 = 0
    private var heardFromScale = false
    private var identifiedAt: TimeInterval?
    private var requestedReadings = false
    private var heartbeatAt: TimeInterval?

    public init(model: AcaiaModel, name: String) {
        self.model = model
        needsHeartbeat = name.asciiUppercased.hasPrefix("PROCHBT")
    }

    static let heartbeat = AcaiaFrame(type: 0x00, payload: [0x02, 0x00])
    static let identify = AcaiaFrame(type: 0x0B, payload: Array("012345678901234".utf8))
    static let requestReadings = AcaiaFrame(type: 0x0C, payload: [9, 0, 1, 1, 2, 2, 5, 3, 4])

    public mutating func upkeep(at time: TimeInterval) -> [Data] {
        var due: [AcaiaFrame] = []
        if needsHeartbeat, heartbeatAt.map({ time - $0 >= 2 }) ?? true {
            heartbeatAt = time
            due.append(Self.heartbeat)
        }
        if identifiedAt.map({ !heardFromScale && time - $0 >= 1 }) ?? true {
            // A scale that has just woken can miss the first one.
            identifiedAt = time
            requestedReadings = false
            due.append(Self.identify)
        } else if !requestedReadings, let identifiedAt, time - identifiedAt >= 0.15 {
            requestedReadings = true
            due.append(Self.requestReadings)
        }
        return due.map(\.data)
    }

    public mutating func receive(_ data: Data, at time: TimeInterval) -> [ScaleEvent] {
        var events: [ScaleEvent] = []
        for result in stream.receive(data) {
            guard case .success(let frame) = result else { rejectedPackets += 1; continue }
            heardFromScale = true
            switch frame.type {
            case 0x0C:
                for item in AcaiaItem.items(in: frame.payload, timerLength: model.timerItemLength) {
                    events += decode(item, at: time)
                }
            case 0x08:
                let status = AcaiaStatus(payload: frame.payload, unitOffset: model.unitOffset)
                if let battery = status.battery, battery <= 100 { events.append(.battery(percent: UInt8(battery), bars: 0)) }
                if let unit = status.unit { statusUnit = unit }
            default: break // The timer's own values already show a change.
            }
        }
        return events
    }

    private mutating func decode(_ item: AcaiaItem, at time: TimeInterval) -> [ScaleEvent] {
        switch item {
        case .battery(let percent):
            return percent <= 100 ? [.battery(percent: UInt8(percent), bars: 0)] : []
        case .timer(let minutes, let seconds, let tenths, let state):
            guard hasTimer else { return [] }
            let value = Double(minutes * 60 + seconds) + Double(tenths) / 10
            elapsed = UInt16(clamping: Int(value))
            return (state ?? timer.observe(value, at: time)).map { [.timer($0)] } ?? []
        case .weight(let raw, var decimals, _, let negative):
            var unit: WeightUnit = decimals >= 3 ? .ounces : .grams
            if model.takesDecimalsFromUnit {
                unit = statusUnit
                decimals = unit == .ounces ? 4 : 2
            }
            let weight = Double(raw) / pow(10, Double(decimals))
            return [.unit(unit), .reading(ScaleReading(weight: negative ? -weight : weight, elapsedSeconds: elapsed))]
        }
    }

    public mutating func data(for control: ScaleControl) -> Data? {
        if control == .tare { return AcaiaFrame(type: 0x04, payload: [0]).data }
        guard hasTimer else { return nil }
        let action: UInt8 = switch control {
        case .reset: 1
        case .pause: 2
        default: 0
        }
        defer { timerCommands &+= 1 }
        return AcaiaFrame(type: 0x0D, payload: [timerCommands, action]).data
    }
}
