import SwiftUI
import ScaleCore

enum CalmTheme {
    static let canvas = Color("CalmCanvas")
    static let surface = Color("CalmSurface")
    static let ink = Color("CalmInk")
    static let secondary = Color("CalmSecondary")
    static let accent = Color("CalmAccent")
    static let rule = Color("CalmRule")
    static let onAccent = Color("CalmOnAccent")
    static let buttonFill = Color("CalmButtonFill")
}

private extension View {
    func calmNavigationSurface() -> some View {
        #if os(iOS)
        toolbarBackground(CalmTheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        #else
        self
        #endif
    }

    func compactNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    func decimalEntry() -> some View {
        #if os(iOS)
        keyboardType(.decimalPad)
        #else
        self
        #endif
    }
}

struct ContentView: View {
    @Bindable var scale: ScaleController
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var weightSize = 88.0
    @State private var showingConnection = false
    @State private var showingRecipe = false
    @State private var showingSettings = false
    @State private var showingWeights = false

    private var weight: String {
        guard let value = scale.displayedWeight, scale.canDisplayMeasurements else { return "—" }
        return value.formatted(.number.precision(.fractionLength(scale.snapshot.unit == .ounces ? 2 : 1)))
    }

    private var flow: String {
        guard let value = scale.snapshot.displayedFlow(at: scale.now), scale.canDisplayMeasurements else { return "—" }
        return value.formatted(.number.precision(.fractionLength(scale.snapshot.unit == .ounces ? 2 : 1)))
    }

    private var elapsed: String {
        guard let value = scale.snapshot.elapsedSeconds(at: scale.now), scale.isConnected else { return "—:—" }
        return String(format: "%02d:%02d", Int(value / 60), Int(value % 60))
    }

    private var liveRatio: String {
        guard let value = scale.currentRatio else { return "1 : —" }
        return "1 : " + value.formatted(.number.precision(.fractionLength(2)))
    }

    var body: some View {
        NavigationStack {
            GeometryReader { screen in
                let landscape = screen.size.width > screen.size.height && !typeSize.isAccessibilitySize
                if typeSize.isAccessibilitySize {
                    ScrollViewReader { scroll in
                        ScrollView {
                            VStack(spacing: 0) {
                                measurementStack(in: screen.size, landscape: false)
                                controls(landscape: false)
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollIndicators(.hidden)
                        #if DEBUG
                        .task {
                            let args = ProcessInfo.processInfo.arguments
                            guard args.contains("--preview"), args.contains("--weight-focus") else { return }
                            try? await Task.sleep(for: .milliseconds(1500))
                            scroll.scrollTo("weightReadout", anchor: .top)
                        }
                        #endif
                    }
                } else {
                    VStack(spacing: 0) {
                        GeometryReader { viewport in
                            measurementContent(in: viewport.size, landscape: landscape)
                        }
                        controls(landscape: landscape)
                    }
                }
            }
            .background(CalmTheme.canvas.ignoresSafeArea())
            .foregroundStyle(CalmTheme.ink)
            .navigationTitle("Dot Remote")
            .compactNavigationTitle()
            .calmNavigationSurface()
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    Button("Saved weights", systemImage: scale.vesselTare.applied == nil ? "cup.and.saucer" : "cup.and.saucer.fill") { showingWeights = true }
                        .labelStyle(.iconOnly)
                        .accessibilityValue(scale.vesselTare.applied?.name ?? "None applied")
                        .accessibilityIdentifier("savedWeightsButton")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Settings", systemImage: "gearshape") { showingSettings = true }
                        .labelStyle(.iconOnly)
                        .accessibilityIdentifier("settingsButton")
                    Button(scale.isConnected ? "Scale" : "Connect", systemImage: "antenna.radiowaves.left.and.right") {
                        showingConnection = true
                    }
                    .accessibilityIdentifier("connectionButton")
                }
            }
            .sheet(isPresented: $showingConnection) { ConnectionView(scale: scale) }
            .sheet(isPresented: $showingRecipe) { RecipeView(scale: scale) }
            .sheet(isPresented: $showingSettings) { SettingsView(scale: scale) }
            .sheet(isPresented: $showingWeights) { SavedWeightsView(scale: scale) }
            #if DEBUG
            .task {
                let args = ProcessInfo.processInfo.arguments
                guard args.contains("--preview") else { return }
                // Present preview sheets after the initial window is attached.
                try? await Task.sleep(for: .milliseconds(600))
                if args.contains("--settings") { showingSettings = true }
                if args.contains("--dose") { showingRecipe = true }
                if args.contains("--weights") || args.contains("--weight-editor") { showingWeights = true }
            }
            #endif
            .onChange(of: scale.phase) { _, next in if next == .connected { showingConnection = false } }
        }
        .tint(CalmTheme.accent)
    }

    private func measurementContent(in size: CGSize, landscape: Bool) -> some View {
        ScrollView { measurementStack(in: size, landscape: landscape) }
            .scrollDisabled(size.height >= 200)
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
    }

    private func measurementStack(in size: CGSize, landscape: Bool) -> some View {
        let compact = size.height < 440
        return VStack(spacing: size.height < 250 ? 8 : (compact ? 12 : 20)) {
            statusRow
            Spacer(minLength: 0)
            if landscape {
                HStack(alignment: .center, spacing: 32) {
                    VStack(spacing: 0) {
                        weightReadout(compact: compact, maximumSize: size.height < 250 ? 52 : 80)
                        ratioReadout
                    }
                    .frame(maxWidth: .infinity)
                    HStack(alignment: .center, spacing: 24) { flowReadout; timerReadout }
                        .frame(maxWidth: .infinity)
                }
            } else {
                weightReadout(compact: compact).id("weightReadout")
                ratioReadout
                Spacer(minLength: 4)
                secondaryReadouts
            }
            guidance
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .frame(minHeight: max(size.height, 0))
    }

    private var statusRow: some View {
        (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))) {
            Label(scale.status, systemImage: scale.isFresh ? "checkmark.circle.fill" : "circle.dotted")
                .frame(maxWidth: .infinity, alignment: .leading)
            if scale.isConnected, let percent = scale.snapshot.batteryPercent {
                Label("\(percent)%", systemImage: batterySymbol(percent))
                    .accessibilityLabel("Scale battery \(percent) percent")
                    .fixedSize()
            }
        }
        .font(.subheadline)
        .foregroundStyle(CalmTheme.secondary)
        .accessibilityIdentifier("connectionStatus")
    }

    private func weightReadout(compact: Bool, maximumSize: Double? = nil) -> some View {
        VStack(spacing: compact ? 0 : 4) {
            Text(weight)
                .font(.system(size: typeSize.isAccessibilitySize ? weightSize : min(weightSize, maximumSize ?? (compact ? 52 : weightSize)), weight: .regular, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.35)
                .contentTransition(.identity)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("weightValue")
            Text(scale.snapshot.unit == .ounces ? "ounces" : "grams").font(compact && !typeSize.isAccessibilitySize ? .caption : .title3).foregroundStyle(CalmTheme.secondary)
        }
        .padding(.vertical, compact ? 0 : 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weight")
        .accessibilityValue(weight == "—" ? "Unavailable" : "\(weight) \(scale.snapshot.unit == .ounces ? "ounces" : "grams")")
    }

    @ViewBuilder private var secondaryReadouts: some View {
        if typeSize.isAccessibilitySize { VStack(spacing: 20) { flowReadout; timerReadout } }
        else { HStack(alignment: .top, spacing: 24) { flowReadout; timerReadout } }
    }

    private var flowReadout: some View {
        VStack(spacing: 6) {
            Text(flow).font(.largeTitle.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(scale.snapshot.unit == .ounces ? "Flow · oz/s" : "Flow · g/s").font(.body).foregroundStyle(CalmTheme.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Flow rate")
        .accessibilityValue(flow == "—" ? "Unavailable" : "\(flow) \(scale.snapshot.unit == .ounces ? "ounces" : "grams") per second")
    }

    private var timerReadout: some View {
        VStack(spacing: 6) {
            Text(elapsed).font(.largeTitle.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text("Shot time").font(.body).foregroundStyle(CalmTheme.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Shot time")
        .accessibilityValue(elapsed == "—:—" ? "Unavailable" : elapsed)
    }

    private var ratioReadout: some View {
        Button { showingRecipe = true } label: {
            Text(liveRatio)
                .font(.title2.monospacedDigit())
                .foregroundStyle(CalmTheme.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Brew ratio")
        .accessibilityValue(liveRatio)
        .accessibilityHint("Set the dry coffee dose")
        .accessibilityIdentifier("recipeButton")
    }

    @ViewBuilder private var guidance: some View {
        VStack(spacing: 6) {
            if scale.isDemo { Text("Preview · simulated readings").font(.footnote) }
            else if let message = scale.message { Text(message) }
            else if scale.snapshot.unit == .ounces { Text("Ratio and auto timer use grams. Change units in Settings.") }
            else if !scale.isConnected { Text("Turn on your DOT and tap Connect.\nDisconnect other scale apps first.") }
            else if !scale.isFresh { Text("Keep the scale awake and nearby. Readings will resume automatically.") }
        }
        .font(.callout)
        .foregroundStyle(CalmTheme.secondary)
        .multilineTextAlignment(.center)
    }

    private func controls(landscape: Bool) -> some View {
        Group {
            if landscape {
                HStack(spacing: 24) {
                    primaryControls
                    if scale.autoEnabled {
                        Rectangle().fill(CalmTheme.rule).frame(width: 0.5, height: 44)
                        autoPicker.frame(width: 220)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    primaryControls
                    if scale.autoEnabled { autoPicker }
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 8)
        .background(CalmTheme.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(CalmTheme.rule).frame(height: 0.5) }
    }

    private var primaryControls: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(spacing: 12) { tareButton; timerControls }
            } else {
                HStack(spacing: 12) {
                    tareButton.frame(maxWidth: .infinity)
                    timerControls.frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var timerControls: some View {
        HStack(spacing: 12) {
            timerButton
            Button { scale.perform(.reset) } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.bordered).controlSize(.large).disabled(!scale.canControlTimer)
            .accessibilityLabel("Reset timer")
            .accessibilityIdentifier("resetTimerButton")
        }
    }

    private var autoPicker: some View {
        HStack(spacing: 12) {
            Text("Auto").foregroundStyle(CalmTheme.ink)
            Spacer(minLength: 8)
            Picker("Auto", selection: Binding<AutoBrewMode?>(
                get: { scale.autoSelected ? scale.autoMode : nil },
                set: { scale.selectAutoMode($0) }
            )) {
                Text("Off").tag(Optional<AutoBrewMode>.none)
                Text("Pour-over").tag(Optional.some(AutoBrewMode.pourOver))
                    .disabled(!scale.autoSelected && (!scale.canControlTimer || scale.snapshot.unit != .grams))
                Text("Espresso").tag(Optional.some(AutoBrewMode.espresso))
                    .disabled(!scale.autoSelected && (!scale.canControlTimer || scale.snapshot.unit != .grams))
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel("Auto brew mode")
            .accessibilityIdentifier("autoBrewPicker")
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, minHeight: 44)
    }

    private var tareButton: some View {
        Button { scale.perform(.tare) } label: {
            Text("Tare").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.bordered).controlSize(.large).disabled(!scale.canControl)
        .accessibilityHint("Sets the scale's current weight to zero")
        .accessibilityIdentifier("tareButton")
    }

    private var timerButton: some View {
        Button { scale.perform(scale.snapshot.timerState == .running ? .pause : .start) } label: {
            Image(systemName: scale.snapshot.timerState == .running ? "pause.fill" : "play.fill")
                .font(.headline).frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.borderedProminent).tint(CalmTheme.buttonFill).foregroundStyle(CalmTheme.onAccent).controlSize(.large).disabled(!scale.canControlTimer)
        .accessibilityLabel(scale.snapshot.timerState == .running ? "Pause timer" : "Start timer")
        .accessibilityIdentifier("timerButton")
    }

    private func batterySymbol(_ percent: UInt8) -> String {
        switch percent {
        case 0..<15: "battery.0percent"
        case 15..<40: "battery.25percent"
        case 40..<65: "battery.50percent"
        case 65..<90: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

private struct RecipeView: View {
    @Bindable var scale: ScaleController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var doseText = ""
    @State private var capturing = false

    private var dose: Double? {
        guard let number = Double(doseText.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: locale.decimalSeparator ?? ".", with: ".")),
              number.isFinite, (0.1...1000).contains(number) else { return nil }
        return number
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Coffee dose").font(.title2.weight(.semibold))
            HStack(spacing: 12) {
                TextField("18", text: $doseText)
                    .decimalEntry()
                    .textFieldStyle(.plain)
                    .font(.largeTitle.monospacedDigit())
                    .accessibilityLabel("Dry coffee dose in grams")
                    .disabled(scale.doseCapture.phase.isActive)
                Text("g").font(.title2).foregroundStyle(CalmTheme.secondary)
            }
            .padding(12)
            .background(CalmTheme.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(CalmTheme.rule, lineWidth: 1) }

            if capturing {
                captureControls
            } else if scale.snapshot.timerState != .running {
                Button("Weigh from scale") { capturing = true }
                    .disabled(!scale.canCaptureDose)
                    .accessibilityHint("Place an empty dosing container on the scale first")
            }
            Text("Uses the current net weight. Changing dose never tares the scale.")
                .font(.footnote).foregroundStyle(CalmTheme.secondary)
            HStack(spacing: 12) {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Use dose") {
                    if let dose, scale.configureRecipe(dose: dose, target: scale.brew.recipe?.targetRatio ?? 2) { dismiss() }
                }
                .buttonStyle(.borderedProminent).tint(CalmTheme.buttonFill)
                .foregroundStyle(CalmTheme.onAccent)
                .disabled(dose == nil || scale.doseCapture.phase.isActive)
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(24)
        .background(CalmTheme.canvas)
        .foregroundStyle(CalmTheme.ink)
        .tint(CalmTheme.accent)
        .onAppear {
            if let dose = scale.brew.recipe?.doseGrams {
                doseText = dose.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(0...6)))
            }
        }
        .onChange(of: scale.doseCapture.phase) { _, phase in
            if case .captured(let grams) = phase {
                doseText = grams.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(0...1)))
            }
        }
        .onDisappear { scale.cancelDoseCapture() }
        .presentationDetents([.height(320), .medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(CalmTheme.canvas)
        #if os(macOS)
        .frame(width: 340)
        #endif
    }

    @ViewBuilder private var captureControls: some View {
        switch scale.doseCapture.phase {
        case .idle:
            Button("Tare empty dosing cup") { scale.beginAutomaticDose() }.disabled(!scale.canCaptureDose)
        case .awaitingTare, .waitingForZero:
            Text("Let the empty container settle at zero.").foregroundStyle(CalmTheme.secondary)
        case .waitingForGrounds:
            Text("Add your dry grounds.").foregroundStyle(CalmTheme.secondary)
        case .settling:
            Text("Keep still…").foregroundStyle(CalmTheme.secondary)
        case .captured:
            Button("Weigh again") { scale.cancelDoseCapture(); scale.beginAutomaticDose() }
                .disabled(!scale.canCaptureDose)
        case .failed(let reason):
            Text(reason).font(.callout).foregroundStyle(CalmTheme.secondary)
            Button("Try again") { scale.cancelDoseCapture(); scale.beginAutomaticDose() }
                .disabled(!scale.canCaptureDose)
        }
    }
}

private struct SettingsView: View {
    @Bindable var scale: ScaleController
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var selectedUnit: WeightUnit = .grams
    @State private var showingWeights = false

    private var validName: Bool { (try? ScaleDeviceName(name)) != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Scale name", text: $name)
                        .accessibilityLabel("Scale name")
                    HStack {
                        Text("\(name.utf8.count)/16 bytes").font(.caption).foregroundStyle(CalmTheme.secondary)
                        Spacer()
                        Button("Save name") { scale.changeName(name) }
                            .disabled(!scale.canEditScaleSettings || !validName || name == scale.deviceName)
                    }
                    Picker("Unit", selection: $selectedUnit) {
                        Text("Grams").tag(WeightUnit.grams)
                        Text("Ounces").tag(WeightUnit.ounces)
                    }
                    .disabled(!scale.canEditScaleSettings)
                } header: { Text("Scale") } footer: {
                    Text(scale.isConnected ? "Name and units are saved on the DOT. Finish the current brew before changing them." : "Connect your DOT to change its name or units.")
                }
                .listRowBackground(CalmTheme.surface)

                Section {
                    Button("Saved weights", systemImage: "cup.and.saucer") { showingWeights = true }
                }
                .listRowBackground(CalmTheme.surface)

                Section("Brewing") {
                    Toggle("Auto brew", isOn: $scale.autoEnabled)
                        .accessibilityIdentifier("autoBrewEnabled")
                }
                .listRowBackground(CalmTheme.surface)
                if let message = scale.message {
                    Section { Text(message).foregroundStyle(CalmTheme.secondary) }
                        .listRowBackground(CalmTheme.surface)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(CalmTheme.canvas)
            .foregroundStyle(CalmTheme.ink)
            .navigationTitle("Settings")
            .compactNavigationTitle()
            .calmNavigationSurface()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $showingWeights) { SavedWeightsView(scale: scale) }
            .onAppear { name = scale.deviceName; selectedUnit = scale.snapshot.unit ?? .grams }
            .onChange(of: selectedUnit) { _, value in
                if value != scale.snapshot.unit { scale.changeUnit(value) }
            }
            .onChange(of: scale.deviceName) { _, value in name = value }
            .onChange(of: scale.snapshot.unit) { _, value in if let value { selectedUnit = value } }
            .onChange(of: scale.busy) { _, busy in
                if !busy, let value = scale.snapshot.unit { selectedUnit = value }
            }
        }
        .tint(CalmTheme.accent)
        #if os(macOS)
        .frame(width: 430, height: 680)
        #endif
    }
}

private struct SavedWeightsView: View {
    @Bindable var scale: ScaleController
    @Environment(\.dismiss) private var dismiss
    @State private var editing: SavedWeight?
    @State private var showingEditor = false

    var body: some View {
        NavigationStack {
            List {
                if let applied = scale.vesselTare.applied {
                    Section("Applied") {
                        LabeledContent(applied.name, value: mass(applied.grams))
                        Button("Clear saved tare") { scale.clearSavedTare() }
                            .disabled(!scale.canUseSavedWeight)
                    }
                    .listRowBackground(CalmTheme.surface)
                }
                Section {
                    if scale.savedWeights.isEmpty {
                        Text("Save the weight of an empty cup or server to reuse it as a tare.")
                            .foregroundStyle(CalmTheme.secondary)
                        Button("Add weight", systemImage: "plus") { addWeight() }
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
                            .accessibilityHint("Apply this vessel's weight as tare")
                            Button { edit(weight) } label: {
                                Image(systemName: "pencil").frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(.borderless).accessibilityLabel("Edit " + weight.name)
                        }
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") { edit(weight) }
                            Button("Delete", systemImage: "trash", role: .destructive) { scale.deleteWeight(weight.id) }
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { scale.deleteWeight(weight.id) }
                            Button("Edit") { edit(weight) }.tint(CalmTheme.accent)
                        }
                    }
                } header: { Text("Saved weights") } footer: {
                    Text("Zero the empty DOT before applying a saved weight. Use grams and pause the timer first. Tare clears the applied weight.")
                }
                .listRowBackground(CalmTheme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(CalmTheme.canvas)
            .foregroundStyle(CalmTheme.ink)
            .navigationTitle("Saved weights")
            .compactNavigationTitle().calmNavigationSurface()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("Add weight", systemImage: "plus") { addWeight() } }
            }
            .sheet(isPresented: $showingEditor) { SavedWeightEditor(scale: scale, weight: editing) }
            #if DEBUG
            .onAppear {
                let args = ProcessInfo.processInfo.arguments
                if args.contains("--preview"), args.contains("--weight-editor") { addWeight() }
            }
            #endif
        }
        .tint(CalmTheme.accent)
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
                    TextField("Name, e.g. espresso cup", text: $name).accessibilityLabel("Vessel name")
                    HStack {
                        TextField("Weight", text: $weightText).decimalEntry().accessibilityLabel("Empty vessel weight in grams")
                        Text("g").foregroundStyle(CalmTheme.secondary)
                    }
                    Button("Capture current weight", systemImage: "scalemass") {
                        if let value = scale.snapshot.grams(at: scale.now) {
                            weightText = value.formatted(.number.grouping(.never).precision(.fractionLength(1)))
                        }
                    }
                    .disabled(!scale.canCaptureVesselWeight)
                } footer: {
                    Text("Weigh the empty vessel on a zeroed DOT, or enter its known weight in grams.")
                }
                .listRowBackground(CalmTheme.surface)
            }
            .scrollContentBackground(.hidden).background(CalmTheme.canvas).foregroundStyle(CalmTheme.ink)
            .navigationTitle(weight == nil ? "Add weight" : "Edit weight")
            .compactNavigationTitle().calmNavigationSurface()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let grams, scale.saveWeight(id: weight?.id, name: name, grams: grams) { dismiss() }
                    }.disabled(!valid)
                }
            }
            .onAppear {
                name = weight?.name ?? ""
                weightText = weight.map { $0.grams.formatted(.number.grouping(.never).precision(.fractionLength(1))) } ?? ""
            }
        }
        .tint(CalmTheme.accent)
    }
}

private struct ConnectionView: View {
    @Bindable var scale: ScaleController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if scale.isConnected {
                    Section {
                        Label(scale.deviceName, systemImage: "checkmark.circle.fill")
                        Button("Refresh state") { scale.refreshState() }.disabled(scale.busy || scale.isDemo)
                        Button("Disconnect") { scale.disconnect() }
                    } header: { Text("Connected scale") }
                } else {
                    Section {
                        HStack {
                            if [.searching, .reconnecting, .connecting, .identifying].contains(scale.phase) { ProgressView() }
                            Text(scale.status)
                        }
                        if let message = scale.message, message != scale.status {
                            Text(message).foregroundStyle(CalmTheme.secondary)
                        }
                        ForEach(scale.nearby) { device in
                            Button { scale.choose(device.id) } label: {
                                HStack {
                                    Label(device.name, systemImage: "scalemass")
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(CalmTheme.secondary)
                                }
                                .padding(.vertical, 6)
                            }
                            .disabled(scale.phase == .connecting || scale.phase == .identifying)
                        }
                        if scale.needsBluetoothSettings {
                            #if os(iOS)
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                Link("Open Settings", destination: url)
                            }
                            #endif
                        } else {
                            Button("Search again") { scale.startDiscovery() }
                                .disabled(scale.phase == .connecting || scale.phase == .identifying)
                        }
                    } header: { Text("Nearby scales") } footer: {
                        Text("Wake your DOT and disconnect the Timemore app or Mac display. Select your scale to connect.")
                    }
                }
                if !scale.model.isEmpty {
                    Section("Device") {
                        LabeledContent("Model", value: scale.model)
                        LabeledContent("Firmware", value: scale.firmware.isEmpty ? "Unknown" : scale.firmware)
                        if !scale.manufacturer.isEmpty { LabeledContent("Manufacturer", value: scale.manufacturer) }
                    }
                    Section {
                        LabeledContent("Packet checksum", value: checksumStatus)
                        if scale.rejectedPackets > 0 {
                            LabeledContent("Rejected packets", value: "\(scale.rejectedPackets)")
                        }
                    } header: { Text("Diagnostics") } footer: {
                        Text(scale.firmware == "v1.0.4"
                             ? "This DOT firmware omits packet checksums. The app still validates packet structure and value ranges."
                             : "Checksums are validated strictly. Zero-checksum compatibility has only been verified on firmware v1.0.4.")
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(CalmTheme.canvas)
            .foregroundStyle(CalmTheme.ink)
            .navigationTitle("Your scale")
            .compactNavigationTitle()
            .calmNavigationSurface()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { if !scale.isConnected { scale.startDiscovery() } }
        }
        .tint(CalmTheme.accent)
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 520)
        #endif
    }

    private var checksumStatus: String {
        switch scale.snapshot.integrity {
        case .verified: "Verified"
        case .unavailable: "Unavailable"
        case nil: "Checking"
        }
    }
}
