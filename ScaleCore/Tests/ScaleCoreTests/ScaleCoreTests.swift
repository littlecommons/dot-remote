import Foundation
import Testing
@testable import ScaleCore

private func bytes(_ hex: String) -> [UInt8] {
    let characters = Array(hex)
    precondition(characters.count.isMultiple(of: 2), "Test hex must contain complete bytes")
    return stride(from: 0, to: characters.count, by: 2).map {
        guard let byte = UInt8(String(characters[$0...($0 + 1)]), radix: 16) else {
            preconditionFailure("Test hex must be valid")
        }
        return byte
    }
}

private func packet(_ payload: [UInt8], command: UInt8 = 1, opcode: UInt8 = 1) -> [UInt8] {
    var data: [UInt8] = [0xA5, 0x5A, opcode, command, 0, UInt8(payload.count)] + payload
    let crc = ScaleProtocol.crc16(data)
    data += [UInt8(crc >> 8), UInt8(truncatingIfNeeded: crc)]
    return data
}

private let recorded = bytes("a55a01010009ffffffe000000000000000")

@Test func standardCRCVector() {
    #expect(ScaleProtocol.crc16("123456789".utf8) == 0x4B37)
}

@Test func firmwareZeroCRCIsExplicitlyUnverified() throws {
    #expect(throws: PacketError.self) { try ScaleProtocol.parse(recorded) }
    let frame = try ScaleProtocol.parse(recorded, allowZeroCRC: true)
    #expect(frame.integrity == .unavailable)
    #expect(try ScaleProtocol.decode(frame) == .measurement(ScaleMeasurement(
        weightCounts: -32, flowCounts: 0, elapsedSeconds: 0, overloaded: false)))
    var corrupt = recorded
    corrupt[corrupt.count - 1] = 1
    #expect(throws: PacketError.self) { try ScaleProtocol.parse(corrupt, allowZeroCRC: true) }
}

@Test(arguments: 1..<17) func allNotificationSplitBoundaries(split: Int) {
    var stream = PacketStream(allowZeroCRC: true)
    let first = stream.receive(Data(recorded.prefix(split)))
    let second = stream.receive(Data(recorded.dropFirst(split)))
    #expect(first.count + second.count == 1)
    #expect(stream.rejectedPackets == 0)
}

@Test func noiseCoalescingAndInvalidLengthsRecover() {
    var stream = PacketStream(allowZeroCRC: true)
    #expect(stream.receive(Data([0xFF, 0xAA, 0xA5])).isEmpty)
    let frames = stream.receive(Data(recorded.dropFirst()) + Data(recorded))
    #expect(frames.count == 2)
    let malformed = bytes("a55a0101ffff")
    #expect(stream.receive(Data(malformed + recorded)).count == 1)
    #expect(stream.rejectedPackets == 1)
}

@Test func crcFailureCannotUpdateMeasurements() {
    var stream = PacketStream()
    var bad = packet(bytes("00000c7f0000000000"))
    bad[6] ^= 1
    #expect(stream.receive(Data(bad)).isEmpty)
    #expect(stream.rejectedPackets == 1)
}

@Test(arguments: ["00000000ffff000000", "0000000003e8000000", "0000000000000e1000", "000000000000000002"])
func invalidFieldRangesRejected(payload: String) throws {
    let frame = try ScaleProtocol.parse(packet(bytes(payload)))
    #expect(throws: PacketError.invalidPayload) { try ScaleProtocol.decode(frame) }
}

@Test func outgoingPacketsMatchPhysicalDeviceCapture() {
    #expect(Array(ScaleRequest.read(.unit).data) == bytes("a55a020600005aa1"))
    #expect(Array(ScaleRequest.read(.battery).data) == bytes("a55a020500005a51"))
    #expect(Array(ScaleRequest.read(.timer).data) == bytes("a55a020200009be0"))
    #expect(Array(ScaleRequest.control(.tare).data) == bytes("a55a030d000064d1"))
}

@Test(arguments: ScaleControl.allCases) func controlsAreExplicitAndChecksummed(control: ScaleControl) throws {
    let request = ScaleRequest.control(control)
    let frame = try ScaleProtocol.parse(Array(request.data))
    #expect(frame.opcode == 3)
    #expect(frame.command == (control == .tare ? 0x0D : 0x02))
    #expect(request.matches(frame))
}

@Test func writeAcknowledgementIsNotTimerState() throws {
    let frame = try ScaleProtocol.parse(bytes("a55a03020001010000"), allowZeroCRC: true)
    #expect(try ScaleProtocol.decode(frame) == .acknowledgement(command: 2, succeeded: true))
    #expect(!ScaleRequest.read(.timer).matches(frame))
}

@Test func readingsRequireFreshDataAndConfirmedGrams() throws {
    var state = ScaleSnapshot()
    let event = try ScaleProtocol.decode(ScaleProtocol.parse(recorded, allowZeroCRC: true))
    state.apply(event, at: 10, integrity: .unavailable)
    #expect(state.grams(at: 10) == nil)
    state.apply(.unit(.grams), at: 10, integrity: .unavailable)
    #expect(state.grams(at: 10) == nil) // Old unit's sample was invalidated.
    state.apply(event, at: 11, integrity: .unavailable)
    #expect(state.grams(at: 11) == -3.2)
    state.apply(.battery(percent: 100, bars: 3), at: 15, integrity: .unavailable)
    #expect(!state.isFresh(at: 15))
    #expect(state.grams(at: 15) == nil)
    #expect(state.elapsedSeconds(at: 15) == nil)
    #expect(state.batteryPercent == 100)
    state.apply(.unit(.ounces), at: 16, integrity: .unavailable)
    state.apply(event, at: 16, integrity: .unavailable)
    #expect(state.grams(at: 16) == nil)
    #expect(state.gramsPerSecond(at: 16) == nil)
}

@Test func overloadHidesWeightAndFlow() throws {
    var state = ScaleSnapshot()
    state.apply(.unit(.grams), at: 1, integrity: .verified)
    let event = try ScaleProtocol.decode(ScaleProtocol.parse(packet(bytes("00000c7f002a001e01"))))
    state.apply(event, at: 2, integrity: .verified)
    #expect(state.grams(at: 2) == nil)
    #expect(state.gramsPerSecond(at: 2) == nil)
    #expect(state.elapsedSeconds(at: 2) == 30)
}

private struct CaptureRow: Decodable {
    let type: String
    let hex: String
    let monotonic: Double
}

@Test(arguments: ScaleControl.allCases)
func timedOutControlsAreNeverRetried(control: ScaleControl) {
    var recovery = StateReadRecovery()
    #expect(recovery.retry(after: .control(control)) == nil)
}

@Test(arguments: StateQuery.allCases)
func lostStateReadsHaveBoundedRecovery(query: StateQuery) {
    var recovery = StateReadRecovery()
    #expect(recovery.retry(after: .read(query)) == .read(query))
    #expect(recovery.retry(after: .read(query)) == .read(query))
    #expect(recovery.retry(after: .read(query)) == nil)
    recovery.reset(query)
    #expect(recovery.retry(after: .read(query)) == .read(query))
}

@Test(arguments: ["tes017-v1.0.4-controls-reference", "tes017-v1.0.4-pour"])
func recordedDeviceSessions(name: String) throws {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "jsonl", subdirectory: "Fixtures"))
    var stream = PacketStream(allowZeroCRC: true)
    var measurements: [ScaleMeasurement] = []
    var timerStates: Set<UInt8> = []
    var batterySeen = false
    for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n") {
        let row = try JSONDecoder().decode(CaptureRow.self, from: Data(line.utf8))
        if row.type == "tx" {
            let frame = try ScaleProtocol.parse(bytes(row.hex))
            let allowed = StateQuery.allCases.map(ScaleRequest.read) + ScaleControl.allCases.map(ScaleRequest.control)
            #expect(allowed.contains { Array($0.data) == bytes(row.hex) })
            #expect(frame.integrity == .verified)
            continue
        }
        for frame in stream.receive(Data(bytes(row.hex))) {
            #expect(frame.integrity == .unavailable)
            switch try ScaleProtocol.decode(frame) {
            case .measurement(let value): measurements.append(value)
            case .timer(let state): timerStates.insert(state.rawValue)
            case .battery(let percent, _): batterySeen = percent == 100
            default: break
            }
        }
    }
    #expect(stream.rejectedPackets == 0)
    #expect(batterySeen)
    #expect(!measurements.isEmpty)
    if name.contains("reference") {
        #expect(measurements.contains { $0.weightCounts == 3199 })
        #expect(timerStates == [1, 2, 3])
    } else {
        #expect(measurements.contains { $0.flowCounts > 0 })
    }
}
