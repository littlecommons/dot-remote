import Foundation

/// Bookoo Mini and Ultra scales, from Bookoo's published protocol:
/// https://github.com/BooKooCode/OpenSource (MIT).
public struct BookooScale: StreamingScale {
    public let hasTimer = true
    public let resumesPausedTimer = false
    public private(set) var rejectedPackets = 0
    private static let length = 20
    private var buffer: [UInt8] = []
    private var timer = TimerObserver()

    public init() {}

    public mutating func receive(_ data: Data, at time: TimeInterval) -> [ScaleEvent] {
        buffer.append(contentsOf: data)
        var events: [ScaleEvent] = []
        while buffer.count >= 2 {
            guard buffer[0] == 0x03, buffer[1] == 0x0B else { buffer.removeFirst(); continue }
            guard buffer.count >= Self.length else { break }
            let packet = Array(buffer.prefix(Self.length))
            guard packet.reduce(0, ^) == 0 else {
                rejectedPackets += 1
                buffer.removeFirst()
                continue
            }
            buffer.removeFirst(Self.length)
            events += decode(packet, at: time)
        }
        return events
    }

    private mutating func decode(_ p: [UInt8], at time: TimeInterval) -> [ScaleEvent] {
        let seconds = Double(Int(p[2]) << 16 | Int(p[3]) << 8 | Int(p[4])) / 1000
        let grams = Double(Int(p[7]) << 16 | Int(p[8]) << 8 | Int(p[9])) / 100
        let flow = Double(Int(p[11]) << 8 | Int(p[12])) / 100
        // Bookoo's scales report grams only. The unit byte is not used.
        var events: [ScaleEvent] = [.unit(.grams)]
        if p[13] <= 100 { events.append(.battery(percent: p[13], bars: 0)) }
        if let state = timer.observe(seconds, at: time) { events.append(.timer(state)) }
        events.append(.reading(ScaleReading(weight: Self.isNegative(p[6]) ? -grams : grams,
                                            flow: Self.isNegative(p[10]) ? -flow : flow,
                                            elapsedSeconds: UInt16(clamping: Int(seconds)))))
        return events
    }

    /// The document describes the sign byte as "+/-".
    private static func isNegative(_ sign: UInt8) -> Bool { sign == UInt8(ascii: "-") }

    public mutating func upkeep(at time: TimeInterval) -> [Data] { [] }

    public mutating func data(for control: ScaleControl) -> Data? {
        let action: UInt8 = switch control {
        case .tare: 0x01
        case .start: 0x04
        case .pause: 0x05
        case .reset: 0x06
        }
        let bytes: [UInt8] = [0x03, 0x0A, action, 0, 0]
        return Data(bytes + [bytes.reduce(0, ^)])
    }
}
