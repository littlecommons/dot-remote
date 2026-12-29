import Foundation
import Testing
@testable import ScaleCore

private func bytes(_ hex: String) -> [UInt8] { hex.split(separator: " ").map { UInt8($0, radix: 16)! } }

/// Acaia's own test vectors, Apache License 2.0:
/// https://github.com/acaia/AcaiaSDK/tree/main/protocol/vectors
private func vectors(_ name: String) throws -> [[String: Any]] {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/acaia"))
    let file = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    let cases = try #require(file["cases"] as? [[String: Any]])
    #expect(!cases.isEmpty)
    return cases
}

struct AcaiaVectorTests {
    @Test func checksums() throws {
        for c in try vectors("checksum") {
            #expect(AcaiaFrame.checksum(bytes(c["payload"] as! String)) == bytes(c["checksum"] as! String), "\(c["name"]!)")
        }
    }

    @Test func commands() throws {
        for c in try vectors("commands") {
            let frame = AcaiaFrame(type: bytes(c["type"] as! String)[0], payload: bytes(c["payload"] as! String))
            #expect(Array(frame.data) == bytes(c["frame"] as! String), "\(c["name"]!)")
        }
    }

    @Test func frames() throws {
        for c in try vectors("frames") {
            var stream = AcaiaStream()
            let results = (c["chunks"] as! [String]).flatMap { stream.receive(Data(bytes($0))) }
            let expected = c["results"] as! [[String: String]]
            #expect(results.count == expected.count, "\(c["name"]!)")
            for (result, want) in zip(results, expected) {
                switch result {
                case .success(let frame):
                    #expect([frame.type] == want["type"].map(bytes), "\(c["name"]!)")
                    #expect(frame.payload == want["payload"].map(bytes), "\(c["name"]!)")
                case .failure(let failure): #expect(failure.rawValue == want["error"], "\(c["name"]!)")
                }
            }
        }
    }

    @Test func events() throws {
        for c in try vectors("events") {
            let items = AcaiaItem.items(in: bytes(c["payload"] as! String), timerLength: c["timer_length"] as! Int)
            let expected = (c["items"] as! [[String: Any]]).map { item -> AcaiaItem in
                switch item["kind"] as! String {
                case "weight": .weight(raw: (item["raw"] as! NSNumber).uint32Value, decimals: item["decimals"] as! Int,
                                       stable: item["stable"] as! Bool, negative: item["negative"] as! Bool)
                case "battery": .battery(item["percent"] as! Int)
                default: .timer(minutes: item["minutes"] as! Int, seconds: item["seconds"] as! Int, tenths: item["tenths"] as! Int,
                                state: (item["state"] as? String).flatMap { ["ready": .reset, "running": .running, "stopped": .paused][$0] })
                }
            }
            #expect(items == expected, "\(c["name"]!)")
        }
    }

    @Test func status() throws {
        for c in try vectors("status") {
            let status = AcaiaStatus(payload: bytes(c["payload"] as! String), unitOffset: c["unit_offset"] as? Int)
            #expect(status.battery == c["battery"] as? Int, "\(c["name"]!)")
            #expect(status.unit == (c["unit"] as? String).map { $0 == "oz" ? .ounces : .grams }, "\(c["name"]!)")
        }
    }

    @Test func models() throws {
        for c in try vectors("models") {
            let name = c["name"] as! String
            let model = AcaiaModel(name: name)
            #expect(model?.rawValue == c["model"] as? String, "\(name)")
            #expect((model?.hasTimer ?? false) == c["timer"] as! Bool, "\(name)")
            guard let model else { continue }
            var scale = AcaiaScale(model: model, name: name)
            #expect(scale.upkeep(at: 0).contains(AcaiaScale.heartbeat.data) == c["heartbeat"] as! Bool, "\(name)")
        }
    }
}

struct AcaiaScaleTests {
    private let event = Data(bytes("EF DD 0C 0D 05 1A 00 00 00 01 0C 07 00 00 00 00 2F 11"))

    @Test func setsUpAgainUntilTheScaleAnswers() {
        var scale = AcaiaScale(model: .lunar, name: "LUNAR-1")
        #expect(scale.upkeep(at: 0) == [AcaiaScale.identify.data])
        #expect(scale.upkeep(at: 0.1).isEmpty)
        #expect(scale.upkeep(at: 0.25) == [AcaiaScale.requestReadings.data])
        #expect(scale.upkeep(at: 1) == [AcaiaScale.identify.data])
        _ = scale.receive(event, at: 1.1)
        #expect(scale.upkeep(at: 1.25) == [AcaiaScale.requestReadings.data])
        #expect(scale.upkeep(at: 9).isEmpty)
    }

    @Test func onyxReadingReachesTheSnapshot() {
        var scale = AcaiaScale(model: .onyx, name: "ACAIAM-O1")
        var snapshot = ScaleSnapshot()
        for event in scale.receive(event, at: 5) { snapshot.apply(event, at: 5, integrity: .verified) }
        #expect(snapshot.grams(at: 5) == 2.6)
        #expect(snapshot.displayedFlow(at: 5) == nil)
        #expect(snapshot.isOverloaded == false)
    }

    @Test func pyxisTakesDecimalsFromItsUnit() {
        var scale = AcaiaScale(model: .pyxis, name: "PYXIS")
        let weight = AcaiaFrame(type: 0x0C, payload: bytes("08 05 D2 04 00 00 01 00")).data
        #expect(scale.receive(weight, at: 0).last == .reading(ScaleReading(weight: 12.34)))
        _ = scale.receive(AcaiaFrame(type: 0x08, payload: bytes("03 5A 05")).data, at: 0)
        #expect(scale.receive(weight, at: 0) == [.unit(.ounces), .reading(ScaleReading(weight: 0.1234))])
    }

    @Test func timerCommandsCountUpAndUmbraGetsNone() {
        var lunar = AcaiaScale(model: .lunar, name: "LUNAR-1")
        #expect(lunar.data(for: .start) == Data(bytes("EF DD 0D 00 00 00 00")))
        #expect(lunar.data(for: .pause) == Data(bytes("EF DD 0D 01 02 01 02")))
        #expect(lunar.data(for: .tare) == Data(bytes("EF DD 04 00 00 00")))
        #expect(lunar.data(for: .reset) == Data(bytes("EF DD 0D 02 01 02 01")))
        var umbra = AcaiaScale(model: .umbra, name: "UMBRA")
        #expect(umbra.data(for: .start) == nil)
        #expect(umbra.data(for: .tare) != nil)
    }
}

struct BookooScaleTests {
    private func packet(ms: Int, grams: Int, sign: Character = "+", flow: Int = 0, battery: UInt8 = 80) -> Data {
        var p: [UInt8] = [0x03, 0x0B, UInt8(ms >> 16), UInt8(ms >> 8 & 255), UInt8(ms & 255), 1, sign.asciiValue!,
                          UInt8(grams >> 16), UInt8(grams >> 8 & 255), UInt8(grams & 255), Character("+").asciiValue!,
                          UInt8(flow >> 8), UInt8(flow & 255), battery, 0, 50, 1, 0, 0]
        p.append(p.reduce(0, ^))
        return Data(p)
    }

    @Test func decodesAReading() {
        var scale = BookooScale()
        let events = scale.receive(packet(ms: 28_400, grams: 3650, flow: 213), at: 0)
        #expect(events.contains(.battery(percent: 80, bars: 0)))
        #expect(events.last == .reading(ScaleReading(weight: 36.5, flow: 2.13, elapsedSeconds: 28)))
        #expect(scale.receive(packet(ms: 0, grams: 1234, sign: "-"), at: 1).last
                == .reading(ScaleReading(weight: -12.34, flow: 0, elapsedSeconds: 0)))
    }

    @Test(arguments: 1..<20) func survivesSplitsAndCorruption(split: Int) {
        var scale = BookooScale()
        let good = packet(ms: 1000, grams: 500)
        var bad = good
        bad[8] ^= 1
        _ = scale.receive(Data([0xFF, 0x03]) + bad, at: 0)
        #expect(scale.rejectedPackets == 1)
        let events = scale.receive(good.prefix(split), at: 0) + scale.receive(good.dropFirst(split), at: 0)
        #expect(events.filter { if case .reading = $0 { true } else { false } }.count == 1)
    }

    @Test func infersTheTimerFromItsValue() {
        var scale = BookooScale()
        func state(_ events: [ScaleEvent]) -> ScaleTimerState? {
            events.compactMap { if case .timer(let s) = $0 { s } else { nil } }.last
        }
        #expect(state(scale.receive(packet(ms: 0, grams: 0), at: 0)) == nil)
        #expect(state(scale.receive(packet(ms: 0, grams: 0), at: 1.3)) == .reset)
        #expect(state(scale.receive(packet(ms: 100, grams: 0), at: 1.4)) == .running)
        #expect(state(scale.receive(packet(ms: 5000, grams: 0), at: 6.3)) == .running)
        #expect(state(scale.receive(packet(ms: 5000, grams: 0), at: 7.6)) == .paused)
        #expect(state(scale.receive(packet(ms: 0, grams: 0), at: 7.7)) == .reset)
    }

    @Test func commandsMatchThePublishedLayout() {
        var scale = BookooScale()
        #expect(scale.data(for: .tare) == Data([0x03, 0x0A, 0x01, 0, 0, 0x08]))
        #expect(scale.data(for: .start) == Data([0x03, 0x0A, 0x04, 0, 0, 0x0D]))
        #expect(scale.data(for: .pause) == Data([0x03, 0x0A, 0x05, 0, 0, 0x0C]))
        #expect(scale.data(for: .reset) == Data([0x03, 0x0A, 0x06, 0, 0, 0x0F]))
    }
}

struct ScaleBrandTests {
    @Test func recognizesScalesAndNothingElse() {
        #expect(ScaleBrand.recognize(name: "TIMEMORE_Dot", services: ["FFF0"]) == .timemore)
        #expect(ScaleBrand.recognize(name: "bookoo_sc 1234", services: []) == .bookoo)
        #expect(ScaleBrand.recognize(name: "PEARLS-1A2B", services: []) == .acaia)
        #expect(ScaleBrand.recognize(name: "BOOKOO_EM 1", services: []) == nil)
        #expect(ScaleBrand.recognize(name: "headphones", services: ["180F"]) == nil)
        #expect(ScaleBrand.recognize(name: nil, services: []) == nil)
        #expect(ScaleBrand.timemore.streamingScale(name: "TIMEMORE_Dot") == nil)
        #expect(ScaleBrand.bookoo.streamingScale(name: "BOOKOO_SC") != nil)
    }
}
