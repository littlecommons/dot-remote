import Foundation
import Testing
@testable import ScaleCore

@Suite struct SavedWeightTests {
    @Test func recordsRoundTripAndValidateOnDecode() throws {
        let weight = try SavedWeight(name: "  Espresso cup  ", grams: 92.4)
        #expect(weight.name == "Espresso cup")
        #expect(try JSONDecoder().decode(SavedWeight.self, from: JSONEncoder().encode(weight)) == weight)
        let bad = Data("{\"id\":\"\(weight.id)\",\"name\":\"Cup\",\"grams\":-1}".utf8)
        #expect(throws: SavedWeightError.self) { try JSONDecoder().decode(SavedWeight.self, from: bad) }
        for name in ["", "\n", "Cup\tname", String(repeating: "x", count: 41)] {
            #expect(throws: SavedWeightError.self) { try SavedWeight(name: name, grams: 92.4) }
        }
        for mass in [0, -1, Double.nan, .infinity, 2000.1] {
            #expect(throws: SavedWeightError.self) { try SavedWeight(name: "Cup", grams: mass) }
        }
    }

    @Test func savedTareUsesSnapshotAndHardwareTareCannotStack() throws {
        let cup = try SavedWeight(name: "Cup", grams: 100)
        var tare = VesselTare()
        tare.apply(cup)
        #expect(tare.netGrams(gross: 0) == -100)
        #expect(tare.netGrams(gross: 136) == 36)
        let edited = try SavedWeight(id: cup.id, name: "Cup", grams: 110)
        #expect(tare.applied != edited) // library edits do not change an active brew
        tare.beginHardwareTare()
        #expect(tare.netGrams(gross: 136) == nil)
        tare.finishHardwareTare(succeeded: false)
        #expect(tare.netGrams(gross: 136) == 36)
        tare.beginHardwareTare()
        tare.finishHardwareTare(succeeded: true)
        #expect(tare.applied == nil && tare.netGrams(gross: 0) == 0)
        tare.apply(cup)
        tare.beginHardwareTare()
        tare.finishHardwareTare(succeeded: false, outcomeKnown: false)
        #expect(tare.applied == nil)
    }

    @Test func savedBaselineRequiresSettledNetZeroAndRatiosUseNetYield() throws {
        var tare = VesselTare()
        tare.apply(try SavedWeight(name: "Server", grams: 319.9))
        var brew = BrewRatioSession()
        brew.configure(try BrewRecipe(doseGrams: 20, targetRatio: 15))
        brew.beginSavedWeightBaseline()
        brew.observe(grams: try #require(tare.netGrams(gross: 0)), at: 0)
        #expect(!brew.baselineIsTared)
        for time in [0.1, 0.2, 0.4] { brew.observe(grams: try #require(tare.netGrams(gross: 319.9)), at: time) }
        #expect(brew.baselineIsTared)
        brew.observe(grams: try #require(tare.netGrams(gross: 359.9)), at: 0.5)
        #expect(abs(try #require(brew.ratio(at: 0.5)) - 2) < 0.0001)
        brew.configure(try BrewRecipe(doseGrams: 10, targetRatio: 15))
        #expect(abs(try #require(brew.ratio(at: 0.5)) - 4) < 0.0001)
    }
}
