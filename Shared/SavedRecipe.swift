import Foundation

/// The dose and ratio change far less often than the app is relaunched, so
/// each device keeps its own. The keys come from the watch app, which had this
/// first; renaming them would lose the dose people already set there.
struct SavedRecipe {
    var dose: Double
    var ratio: Double

    static func load() -> SavedRecipe? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: "dot.watchDose") != nil else { return nil }
        return SavedRecipe(dose: defaults.double(forKey: "dot.watchDose"), ratio: defaults.double(forKey: "dot.watchRatio"))
    }

    func save() {
        UserDefaults.standard.set(dose, forKey: "dot.watchDose")
        UserDefaults.standard.set(ratio, forKey: "dot.watchRatio")
    }
}
