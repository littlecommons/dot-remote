import Foundation
import Testing
@testable import ScaleCore

struct SmoothCurveTests {
    private static let wobble: [Double] = [0.1, -0.1, 0, 0.2, -0.2, 0.1, 0]

    private static func readings(_ seconds: Double, _ value: (Double) -> Double) -> [(time: TimeInterval, value: Double)] {
        (0...Int(seconds * 10)).map { (Double($0) / 10, value(Double($0) / 10)) }
    }

    @Test func keepsRealPeaksAndNeverGoesPastThem() throws {
        let raw = Self.readings(40, BrewRecordingTests.pressed)
        let curve = SmoothCurve(raw, spacing: 0.5, noise: 0.6)
        let drawn = stride(from: 0, through: 40, by: 0.01).compactMap { curve.value(at: $0) }
        #expect(abs(try #require(drawn.max()) - raw.map(\.value).max()!) < 0.01)
        #expect(try #require(drawn.min()) >= 0)
        for window in [1.0...3, 3.2...5.6, 7...8.4, 12.4...13.1, 15...17] {
            let real = raw.filter { window.contains($0.time) }.map(\.value)
            let line = stride(from: window.lowerBound, through: window.upperBound, by: 0.01).compactMap { curve.value(at: $0) }
            #expect(abs(line.max()! - real.max()!) < 0.6 && abs(line.min()! - real.min()!) < 0.6)
        }
    }

    @Test func endsAtTheLatestReadingAtEveryMoment() {
        let raw = Self.readings(20, BrewRecordingTests.pressed)
        for count in 1...raw.count {
            let curve = SmoothCurve(Array(raw.prefix(count)), spacing: 0.5, noise: 0.6)
            #expect(curve.points.last?.time == raw[count - 1].time)
            #expect(curve.points.last?.value == raw[count - 1].value)
        }
    }

    @Test func removesNoiseWithoutLeavingTheReadings() {
        let raw = Self.readings(30) { t in t * 1.5 + Self.wobble[Int((t * 10).rounded()) % 7] }
        let curve = SmoothCurve(raw, spacing: 0.5, noise: 0.6)
        func turns(_ values: [Double]) -> Int {
            let changes = zip(values, values.dropFirst()).map { $1 - $0 }.filter { abs($0) > 0.0001 }
            return zip(changes, changes.dropFirst()).filter { $0 * $1 < 0 }.count
        }
        #expect(turns(raw.map(\.value)) > 50)
        #expect(turns(raw.compactMap { curve.value(at: $0.time) }) < 5)
        #expect(raw.allSatisfy { abs(curve.value(at: $0.time)! - $0.value) < 0.6 })
    }

    @Test func whatIsAlreadyDrawnStaysStill() {
        let raw = Self.readings(30) { t in t * 1.5 + Self.wobble[Int((t * 10).rounded()) % 7] }
        let early = SmoothCurve(Array(raw.prefix(200)), spacing: 0.5, noise: 0.6)
        let late = SmoothCurve(raw, spacing: 0.5, noise: 0.6)
        #expect(stride(from: 0, through: 18, by: 0.1).allSatisfy { abs(early.value(at: $0)! - late.value(at: $0)!) < 0.05 })
    }

    @Test func smallInputs() {
        #expect(SmoothCurve([], spacing: 0.5, noise: 1).value(at: 1) == nil)
        #expect(SmoothCurve([(2, 5)], spacing: 0.5, noise: 1).value(at: 9) == 5)
        #expect(SmoothCurve([(0, 0), (1, 10)], spacing: 0.5, noise: 1).value(at: 0.5) == 5)
    }
}

struct AxisScaleTests {
    @Test(arguments: [(62.0, 5, 20.0, 80.0), (36, 5, 10, 40), (10, 5, 2, 10), (300, 6, 50, 300), (301, 6, 100, 400),
                      (3, 3, 1, 3), (37.9, 2, 20, 40), (0.4, 4, 0.1, 0.4), (45, 2, 25, 50), (4.5, 2, 5, 5), (2000, 5, 500, 2000)])
    func roundSteps(value: Double, intervals: Int, step: Double, top: Double) {
        let axis = AxisScale(covering: value, intervals: intervals)
        #expect(abs(axis.step - step) < 0.0001)
        #expect(abs(axis.top - top) < 0.0001)
        #expect(axis.ticks.first == 0 && abs(axis.ticks.last! - top) < 0.0001)
        #expect(axis.ticks.count <= intervals + 1)
    }

    @Test func survivesOddValues() {
        for value in [0, -5, .nan, .infinity] { #expect(AxisScale(covering: value, intervals: 0).top > 0) }
    }
}
