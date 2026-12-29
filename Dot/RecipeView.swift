import ScaleCore
import SwiftUI

struct RecipeView: View {
    @Bindable var scale: ScaleController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var doseText = ""
    @State private var ratioText = ""
    @State private var capturing = false

    private var recipe: BrewRecipe? {
        guard let dose = number(doseText), let ratio = number(ratioText) else { return nil }
        return try? BrewRecipe(doseGrams: dose, targetRatio: ratio)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("coffee dose").font(.title2.weight(.semibold))
                fields
                if capturing {
                    captureControls
                } else if scale.snapshot.timerState != .running {
                    Button("weigh from scale") { capturing = true }
                        .foregroundStyle(CalmTheme.accent)
                        .opacity(scale.canCaptureDose ? 1 : 0.45)
                        .disabled(!scale.canCaptureDose)
                        .accessibilityHint("place an empty dosing container on the scale first")
                }
                Text(recipe.map { "target \(text($0.targetYieldGrams, places: 1)) g in the cup" } ?? "enter a dose and a ratio")
                    .accessibilityIdentifier("targetYield")
                Text("changing the dose never tares the scale.")
                    .font(.footnote).foregroundStyle(CalmTheme.secondary)
                HStack(spacing: 12) {
                    Button("cancel") { dismiss() }
                        .buttonStyle(CalmButtonStyle())
                        .keyboardShortcut(.cancelAction)
                    Button("use dose", action: save)
                        .buttonStyle(CalmButtonStyle(prominent: true))
                        .disabled(recipe == nil || scale.doseCapture.phase.isActive)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(CalmTheme.canvas)
        .calmText()
        .onAppear {
            doseText = scale.brew.recipe.map { text($0.doseGrams, places: 6) } ?? ""
            ratioText = text(scale.brew.recipe?.targetRatio ?? 2, places: 2)
        }
        .onChange(of: scale.doseCapture.phase) { _, phase in
            if case .captured(let grams) = phase { doseText = text(grams, places: 1) }
        }
        .onDisappear { scale.cancelDoseCapture() }
        .presentationDetents([.height(385), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(CalmTheme.canvas)
        #if os(macOS)
        .frame(width: 360, height: 430)
        #endif
    }

    private var fields: some View {
        (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))) {
            RecipeField(label: "dose", suffix: "g", placeholder: "18", text: $doseText)
                .accessibilityLabel("dry coffee dose in grams")
                .disabled(scale.doseCapture.phase.isActive)
            RecipeField(label: "ratio", prefix: "1 :", placeholder: "2", text: $ratioText)
                .accessibilityLabel("target ratio, grams in the cup for each gram of coffee")
        }
    }

    @ViewBuilder private var captureControls: some View {
        switch scale.doseCapture.phase {
        case .idle:
            Button("tare empty dosing cup") { scale.beginAutomaticDose() }.disabled(!scale.canCaptureDose)
        case .awaitingTare, .waitingForZero:
            Text("let the empty container settle at zero.").foregroundStyle(CalmTheme.secondary)
        case .waitingForGrounds:
            Text("add your dry grounds.").foregroundStyle(CalmTheme.secondary)
        case .settling:
            Text("keep still…").foregroundStyle(CalmTheme.secondary)
        case .captured:
            Button("weigh again") { scale.cancelDoseCapture(); scale.beginAutomaticDose() }
                .disabled(!scale.canCaptureDose)
        case .failed(let reason):
            Text(reason).font(.callout).foregroundStyle(CalmTheme.secondary)
            Button("try again") { scale.cancelDoseCapture(); scale.beginAutomaticDose() }
                .disabled(!scale.canCaptureDose)
        }
    }

    private func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: locale.decimalSeparator ?? ".", with: "."))
    }

    private func text(_ value: Double, places: Int) -> String {
        value.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(0...places)))
    }

    private func save() {
        guard let recipe, scale.configureRecipe(dose: recipe.doseGrams, target: recipe.targetRatio) else { return }
        if !scale.isDemo { SavedRecipe(dose: recipe.doseGrams, ratio: recipe.targetRatio).save() }
        dismiss()
    }
}

private struct RecipeField: View {
    let label: String
    var prefix: String?
    var suffix: String?
    let placeholder: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline).foregroundStyle(CalmTheme.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let prefix { Text(prefix).foregroundStyle(CalmTheme.secondary) }
                TextField(placeholder, text: $text)
                    .decimalEntry()
                    .textFieldStyle(.plain)
                    .monospacedDigit()
                if let suffix { Text(suffix).foregroundStyle(CalmTheme.secondary) }
            }
            .font(.title)
        }
        .padding(12)
        .background(CalmTheme.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(CalmTheme.rule, lineWidth: 1) }
    }
}
