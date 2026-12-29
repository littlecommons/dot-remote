import ScaleCore
import SwiftUI

struct SavedWeightsView: View {
    @Bindable var scale: ScaleController
    @Environment(\.dismiss) private var dismiss
    @State private var editing: SavedWeight?
    @State private var showingEditor = false

    var body: some View {
        NavigationStack {
            List {
                if let applied = scale.vesselTare.applied {
                    Section("applied") {
                        LabeledContent(applied.name, value: mass(applied.grams))
                        Button("clear saved tare") { scale.clearSavedTare() }
                            .disabled(!scale.canUseSavedWeight)
                    }
                    .listRowBackground(CalmTheme.surface)
                }
                Section {
                    if scale.savedWeights.isEmpty {
                        Text("save the weight of an empty cup or server to reuse it as a tare.")
                            .foregroundStyle(CalmTheme.secondary)
                        Button("add weight", systemImage: "plus") { addWeight() }
                    }
                    ForEach(scale.savedWeights) { weight in
                        HStack(spacing: 12) {
                            Button {
                                if scale.applySavedWeight(weight) { dismiss() }
                            } label: {
                                HStack {
                                    Text(weight.name).foregroundStyle(CalmTheme.ink)
                                    Spacer(minLength: 12)
                                    Text(mass(weight.grams)).foregroundStyle(CalmTheme.secondary)
                                }
                                .frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).disabled(!scale.canUseSavedWeight)
                            .accessibilityHint("apply this vessel's weight as tare")
                            Button { edit(weight) } label: {
                                Image(systemName: "pencil").frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(.borderless).accessibilityLabel("edit " + weight.name)
                        }
                        .contextMenu {
                            Button("edit", systemImage: "pencil") { edit(weight) }
                            Button("delete", systemImage: "trash", role: .destructive) { scale.deleteWeight(weight.id) }
                        }
                        .swipeActions {
                            Button("delete", role: .destructive) { scale.deleteWeight(weight.id) }
                            Button("edit") { edit(weight) }.tint(CalmTheme.accent)
                        }
                    }
                } header: { Text("saved weights") } footer: {
                    Text("zero the empty scale before applying a saved weight. use grams and pause the timer first. tare clears the applied weight.")
                }
                .listRowBackground(CalmTheme.surface)
            }
            .textCase(nil)
            .scrollContentBackground(.hidden)
            .background(CalmTheme.canvas)
            .foregroundStyle(CalmTheme.ink)
            .calmTitle("saved weights")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("add weight", systemImage: "plus") { addWeight() } }
            }
            .sheet(isPresented: $showingEditor) { SavedWeightEditor(scale: scale, weight: editing) }
            #if DEBUG
            .onAppear {
                let args = ProcessInfo.processInfo.arguments
                if args.contains("--preview"), args.contains("--weight-editor") { addWeight() }
            }
            #endif
        }
        .calmText()
    }

    private func mass(_ grams: Double) -> String { grams.formatted(.number.precision(.fractionLength(1))) + " g" }
    private func addWeight() { editing = nil; showingEditor = true }
    private func edit(_ weight: SavedWeight) { editing = weight; showingEditor = true }
}

private struct SavedWeightEditor: View {
    @Bindable var scale: ScaleController
    let weight: SavedWeight?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var name = ""
    @State private var weightText = ""

    private var grams: Double? {
        Double(weightText.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: locale.decimalSeparator ?? ".", with: "."))
    }
    private var valid: Bool { grams.map { (try? SavedWeight(name: name, grams: $0)) != nil } ?? false }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("name, e.g. espresso cup", text: $name).accessibilityLabel("vessel name")
                    HStack {
                        TextField("weight", text: $weightText).decimalEntry().accessibilityLabel("empty vessel weight in grams")
                        Text("g").foregroundStyle(CalmTheme.secondary)
                    }
                    Button("capture current weight", systemImage: "scalemass") {
                        if let value = scale.snapshot.grams(at: scale.now) {
                            weightText = value.formatted(.number.grouping(.never).precision(.fractionLength(1)))
                        }
                    }
                    .disabled(!scale.canCaptureVesselWeight)
                } footer: {
                    Text("weigh the empty vessel on a zeroed scale, or enter its known weight in grams.")
                }
                .listRowBackground(CalmTheme.surface)
            }
            .textCase(nil)
            .scrollContentBackground(.hidden).background(CalmTheme.canvas).foregroundStyle(CalmTheme.ink)
            .calmTitle(weight == nil ? "add weight" : "edit weight")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("save") {
                        if let grams, scale.saveWeight(id: weight?.id, name: name, grams: grams) { dismiss() }
                    }.disabled(!valid)
                }
            }
            .onAppear {
                name = weight?.name ?? ""
                weightText = weight.map { $0.grams.formatted(.number.grouping(.never).precision(.fractionLength(1))) } ?? ""
            }
        }
        .calmText()
    }
}
