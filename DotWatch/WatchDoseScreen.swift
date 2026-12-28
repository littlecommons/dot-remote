import SwiftUI

/// Dose and ratio share the Digital Crown: tap one, then turn.
struct WatchDoseScreen: View {
    enum Field: Hashable { case dose, ratio }
    let scale: ScaleController
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    @State private var dose: Double
    @State private var ratio: Double

    init(scale: ScaleController) {
        self.scale = scale
        _dose = State(initialValue: scale.brew.recipe?.doseGrams ?? 18)
        _ratio = State(initialValue: scale.brew.recipe?.targetRatio ?? 2)
    }

    /// The crown reports values between steps while it turns.
    private func tenth(_ value: Double) -> Double { (value * 10).rounded() / 10 }
    private func text(_ value: Double) -> String { tenth(value).formatted(.number.precision(.fractionLength(1))) }
    private var recipe: SavedRecipe { SavedRecipe(dose: tenth(dose), ratio: tenth(ratio)) }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                box("dose", text(dose) + " g", .dose)
                    .digitalCrownRotation($dose, from: 1, through: 100, by: 0.1, sensitivity: .medium)
                    .accessibilityAdjustableAction { adjust(&dose, $0, 1...100) }
                box("ratio", "1 : " + text(ratio), .ratio)
                    .digitalCrownRotation($ratio, from: 1, through: 25, by: 0.1, sensitivity: .medium)
                    .accessibilityAdjustableAction { adjust(&ratio, $0, 1...25) }
            }
            Text("tap at " + (recipe.dose * recipe.ratio).formatted(.number.precision(.fractionLength(0...1))) + " g")
                .font(.footnote).foregroundStyle(CalmPalette.secondary)
                .accessibilityLabel("wrist tap at \(Int((recipe.dose * recipe.ratio).rounded())) grams")
            Spacer(minLength: 0)
            Button("use dose") {
                if scale.configureRecipe(dose: recipe.dose, target: recipe.ratio) { recipe.save(); dismiss() }
            }
            .buttonStyle(.borderedProminent).tint(CalmPalette.buttonFill)
        }
        .padding(.horizontal, 6)
        .foregroundStyle(CalmPalette.ink)
        .onAppear { focus = .dose }
    }

    private func box(_ label: String, _ value: String, _ field: Field) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.footnote).foregroundStyle(CalmPalette.secondary)
            Text(value).font(.system(.title3, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8).padding(.horizontal, 4)
        .background(CalmPalette.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(focus == field ? CalmPalette.accent : .clear, lineWidth: 2)
        }
        .focusable()
        .focused($focus, equals: field)
        .onTapGesture { focus = field }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }

    private func adjust(_ value: inout Double, _ direction: AccessibilityAdjustmentDirection, _ range: ClosedRange<Double>) {
        let step = direction == .increment ? 0.1 : -0.1
        value = min(max(tenth(value + step), range.lowerBound), range.upperBound)
    }
}
