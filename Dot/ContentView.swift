import ScaleCore
import SwiftUI

/// What the main screen shows at one moment, live or picked from the graph.
struct BrewNumbers: Equatable {
    var weight = "—"
    var flow = "—"
    var elapsed = "—:—"
    var ratio: String?
    var isOunces = false
    var target: Double?
    var progress: TargetProgress?

    @MainActor init(scale: ScaleController) {
        isOunces = scale.snapshot.unit == .ounces
        let places = isOunces ? 2 : 1
        if let value = scale.displayedWeight { weight = Self.text(value, places) }
        if let value = scale.displayedFlow { flow = Self.text(max(value, 0), places) }
        if scale.isConnected, let value = scale.snapshot.elapsedSeconds(at: scale.now) { elapsed = Self.clock(Double(value)) }
        guard let recipe = scale.brew.recipe else { return }
        target = recipe.targetYieldGrams
        ratio = "—"
        if let value = scale.currentRatio {
            ratio = Self.text(value, 2)
            progress = TargetProgress(yield: value * recipe.doseGrams, target: recipe.targetYieldGrams)
        }
    }

    /// The same numbers at a moment in the graph.
    func at(_ sample: BrewSample, dose: Double?) -> BrewNumbers {
        var numbers = self
        numbers.weight = Self.text(sample.grams, 1)
        numbers.elapsed = Self.clock(sample.time)
        if let dose { numbers.ratio = Self.text(max(sample.grams, 0) / dose, 2) }
        return numbers
    }

    var unit: String { isOunces ? "ounces" : "grams" }

    /// The line under the weight.
    var goal: String {
        guard !isOunces, let target else { return unit }
        let goal = target.formatted(.number.precision(.fractionLength(0...1)))
        guard let progress, progress.gramsOver >= 0.05 else { return "of \(goal) g" }
        return "\(Self.text(progress.gramsOver, 1)) over \(goal) g"
    }

    var spokenWeight: String {
        guard weight != "—" else { return "unavailable" }
        guard !isOunces, let target else { return "\(weight) \(unit)" }
        let goal = target.formatted(.number.precision(.fractionLength(0...1)))
        if let progress, progress.gramsOver >= 0.05 {
            return "\(weight) grams, \(Self.text(progress.gramsOver, 1)) grams over the target of \(goal)"
        }
        return "\(weight) grams of \(goal)"
    }

    private static func text(_ value: Double, _ places: Int) -> String {
        value.formatted(.number.grouping(.never).precision(.fractionLength(places)))
    }

    private static func clock(_ seconds: Double) -> String {
        String(format: "%02d:%02d", Int(seconds) / 60, Int(seconds) % 60)
    }
}

struct ContentView: View {
    enum Page { case numbers, graph }
    @Bindable var scale: ScaleController
    /// The paired watch is on screen and holding the scale.
    var inUseElsewhere = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var page = Page.numbers
    @State private var selectedTime: TimeInterval?
    @State private var showingConnection = false
    @State private var showingRecipe = false
    @State private var showingSettings = false
    @State private var showingWeights = false

    private var numbers: BrewNumbers {
        let live = BrewNumbers(scale: scale)
        guard page == .graph, let selectedTime, let sample = scale.recording.samples.nearest(to: selectedTime) else { return live }
        return live.at(sample, dose: scale.brew.recipe?.doseGrams)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { screen in
                let layout = ScreenLayout(screen, isAccessibilitySize: typeSize.isAccessibilitySize)
                if typeSize.isAccessibilitySize {
                    ScrollView {
                        VStack(spacing: 0) {
                            readings(layout)
                            ControlPanel(scale: scale, layout: layout) { showingConnection = true }
                        }
                        .frame(minHeight: screen.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                } else {
                    VStack(spacing: 0) {
                        readings(layout)
                            .frame(height: layout.foldDown?.lowerBound)
                        if let fold = layout.foldDown { Color.clear.frame(height: fold.upperBound - fold.lowerBound) }
                        ControlPanel(scale: scale, layout: layout) { showingConnection = true }
                    }
                }
            }
            .background(CalmTheme.field.ignoresSafeArea())
            .navigationTitle("dot remote")
            .calmNavigationSurface(CalmTheme.field)
            .toolbar { toolbar }
            .sheet(isPresented: $showingConnection) { ConnectionView(scale: scale) }
            .sheet(isPresented: $showingRecipe) { RecipeView(scale: scale) }
            .sheet(isPresented: $showingSettings) { SettingsView(scale: scale) }
            .sheet(isPresented: $showingWeights) { SavedWeightsView(scale: scale) }
            #if DEBUG
            .task { await showPreviewSheet() }
            #endif
            .onChange(of: scale.phase) { _, next in if next == .connected { showingConnection = false } }
        }
        .calmText()
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button("saved weights", systemImage: scale.vesselTare.applied == nil ? "cup.and.saucer" : "cup.and.saucer.fill") { showingWeights = true }
                .labelStyle(.iconOnly)
                .accessibilityValue(scale.vesselTare.applied?.name ?? "none applied")
                .accessibilityIdentifier("savedWeightsButton")
        }
        ToolbarItem(placement: .principal) {
            Picker("view", selection: $page) {
                Text("numbers").tag(Page.numbers)
                Text("graph").tag(Page.graph)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 200)
            .accessibilityIdentifier("pagePicker")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button("settings", systemImage: "gearshape") { showingSettings = true }
                .labelStyle(.iconOnly)
                .accessibilityIdentifier("settingsButton")
            Button(scale.isConnected ? "scale" : "connect", systemImage: "antenna.radiowaves.left.and.right") { showingConnection = true }
                .labelStyle(.iconOnly)
                .accessibilityIdentifier("connectionButton")
        }
    }

    private func readings(_ layout: ScreenLayout) -> some View {
        VStack(spacing: 0) {
            StatusRow(status: scale.status, isFresh: scale.isFresh, battery: scale.isConnected ? scale.snapshot.batteryPercent : nil)
                .padding(.horizontal, 24).padding(.top, 4)
            switch page {
            case .numbers: NumbersPage(numbers: numbers, layout: layout) { showingRecipe = true }
            case .graph:
                GraphPage(numbers: numbers, samples: scale.recording.samples, layout: layout,
                          selectedTime: $selectedTime) { showingRecipe = true }
            }
            if let guidance {
                Text(guidance)
                    .font(.callout)
                    .foregroundStyle(CalmTheme.fieldSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24).padding(.bottom, 12)
                    .padding(.leading, layout.foldAcross?.upperBound ?? 0)
                    .accessibilityIdentifier("guidance")
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var guidance: String? {
        if scale.isDemo { return "preview · simulated readings" }
        if inUseElsewhere, !scale.isConnected { return "your apple watch is using the scale.\nleave dot remote there first." }
        if let message = scale.message { return message }
        if scale.snapshot.unit == .ounces { return "ratio, graph and auto timer use grams." }
        if !scale.isConnected { return "turn on your scale and tap connect.\nclose other scale apps first." }
        if !scale.isFresh { return "keep the scale awake and nearby. readings will resume automatically." }
        return nil
    }

    #if DEBUG
    private func showPreviewSheet() async {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("--preview") else { return }
        if args.contains("--graph") { page = .graph } else if args.contains("--numbers") { page = .numbers }
        // Present preview sheets after the initial window is attached.
        try? await Task.sleep(for: .milliseconds(600))
        if args.contains("--settings") { showingSettings = true }
        if args.contains("--dose") { showingRecipe = true }
        if args.contains("--weights") || args.contains("--weight-editor") { showingWeights = true }
        if args.contains("--read") { selectedTime = 17 }
    }
    #endif
}

private struct StatusRow: View {
    let status: String
    let isFresh: Bool
    let battery: UInt8?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))) {
            Label(status, systemImage: isFresh ? "circle.fill" : "circle.dotted")
                .labelStyle(DotLabelStyle())
                .frame(maxWidth: .infinity, alignment: .leading)
            if let battery {
                Label("\(battery)%", systemImage: symbol(battery))
                    .accessibilityLabel("scale battery \(battery) percent")
                    .fixedSize()
            }
        }
        .font(.subheadline)
        .foregroundStyle(CalmTheme.fieldSecondary)
        .accessibilityIdentifier("connectionStatus")
    }

    private func symbol(_ percent: UInt8) -> String {
        switch percent {
        case 0..<15: "battery.0percent"
        case 15..<40: "battery.25percent"
        case 40..<65: "battery.50percent"
        case 65..<90: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

private struct DotLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.imageScale(.small).foregroundStyle(CalmTheme.accent)
            configuration.title
        }
    }
}

// MARK: - Numbers

private struct NumbersPage: View {
    let numbers: BrewNumbers
    let layout: ScreenLayout
    let editDose: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if layout.style == .wide {
            Columns(layout: layout, share: 0.54) {
                RingReadout(numbers: numbers, showsGoal: true)
                    .frame(maxWidth: 600, maxHeight: 600)
                    .padding(.horizontal, 24).padding(.vertical, 12)
            } trailing: {
                VStack(spacing: 20 * layout.zoom) {
                    RatioButton(ratio: numbers.ratio, size: 60 * layout.zoom, action: editDose)
                    flowAndTime(size: 60 * layout.zoom)
                }
                .padding(.horizontal, 24)
            }
        } else if layout.style == .short {
            HStack(spacing: 20) {
                TargetRing(progress: numbers.progress)
                    .overlay { RatioButton(ratio: numbers.ratio, size: 30, action: editDose).padding(24) }
                    .frame(maxWidth: 230)
                WeightReadout(numbers: numbers, size: 140, goalFont: .title3).frame(maxWidth: .infinity)
                VStack(spacing: 14) {
                    Readout(label: numbers.isOunces ? "flow, oz/s" : "flow, g/s", spoken: "flow rate", value: numbers.flow, size: 40)
                    Readout(label: "shot time", spoken: "shot time", value: numbers.elapsed, size: 40)
                }
                .frame(width: 140)
            }
            .padding(.horizontal, 24).padding(.vertical, 6)
            .frame(maxHeight: .infinity)
        } else if typeSize.isAccessibilitySize {
            VStack(spacing: 28) {
                RingReadout(numbers: numbers, showsGoal: false)
                Text(numbers.goal).font(.title2).foregroundStyle(CalmTheme.fieldSecondary).accessibilityHidden(true)
                RatioButton(ratio: numbers.ratio, size: 40, action: editDose)
                flowAndTime(size: 46)
            }
            .frame(maxWidth: 560)
            .padding(24)
        } else {
            VStack(spacing: 0) {
                RingReadout(numbers: numbers, showsGoal: true)
                    .frame(maxWidth: 321 * layout.zoom, maxHeight: 321 * layout.zoom)
                    .padding(.vertical, 12)
                    .frame(maxHeight: .infinity)
                // The ring gives way on a short screen. The numbers do not.
                Group {
                    RatioButton(ratio: numbers.ratio, size: 40 * layout.zoom, action: editDose)
                    HStack(alignment: .top, spacing: 16) { flowAndTime(size: 46 * layout.zoom) }
                        .frame(maxWidth: 380 * layout.zoom)
                        .padding(.top, 8 * layout.zoom).padding(.bottom, 16 * layout.zoom)
                }
                .layoutPriority(1)
            }
            .padding(.horizontal, 24)
        }
    }

    @ViewBuilder private func flowAndTime(size: Double) -> some View {
        Readout(label: numbers.isOunces ? "flow, oz/s" : "flow, g/s", spoken: "flow rate", value: numbers.flow, size: size)
        Readout(label: "shot time", spoken: "shot time", value: numbers.elapsed, size: size)
    }
}

/// The weight inside the ring, sized with it.
private struct RingReadout: View {
    let numbers: BrewNumbers
    let showsGoal: Bool

    var body: some View {
        TargetRing(progress: numbers.progress)
            .overlay {
                GeometryReader { box in
                    let side = min(box.size.width, box.size.height)
                    VStack(spacing: 0) {
                        Text(numbers.weight).font(.numeral(side * 0.27)).lineLimit(1).minimumScaleFactor(0.4)
                        if showsGoal {
                            Text(numbers.goal).font(.system(size: max(side * 0.062, 15), design: .serif))
                                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                                .foregroundStyle(CalmTheme.fieldSecondary)
                        }
                    }
                    .frame(width: side * 0.7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("weight")
            .accessibilityValue(numbers.spokenWeight)
            .accessibilityIdentifier("weightValue")
    }
}

private struct WeightReadout: View {
    let numbers: BrewNumbers
    let size: Double
    let goalFont: Font
    var goal: String?
    var alignment: HorizontalAlignment = .center

    var body: some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(numbers.weight).font(.numeral(size)).lineLimit(1).minimumScaleFactor(0.3)
            Text(goal ?? numbers.goal).font(goalFont).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(CalmTheme.fieldSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("weight")
        .accessibilityValue(numbers.spokenWeight)
        .accessibilityIdentifier("weightValue")
    }
}

private struct RatioButton: View {
    let ratio: String?
    @ScaledMetric private var size: Double
    let action: () -> Void

    init(ratio: String?, size: Double, action: @escaping () -> Void) {
        self.ratio = ratio
        _size = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(ratio.map { "1 : " + $0 } ?? "set dose")
                .font(ratio == nil ? .title2 : .numeral(size))
                .underline(ratio == nil)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("brew ratio")
        .accessibilityValue(ratio.map { $0 == "—" ? "unavailable, tare to begin" : "1 to \($0)" } ?? "no dose set")
        .accessibilityHint("set the coffee dose and ratio")
        .accessibilityIdentifier("recipeButton")
    }
}

private struct Readout: View {
    let label: String
    let spoken: String
    let value: String
    @ScaledMetric private var size: Double

    init(label: String, spoken: String, value: String, size: Double) {
        self.label = label
        self.spoken = spoken
        self.value = value
        _size = ScaledMetric(wrappedValue: size, relativeTo: .largeTitle)
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(value).font(.numeral(size)).lineLimit(1).minimumScaleFactor(0.5)
            Text(label).font(size > 64 ? .title3 : .body).foregroundStyle(CalmTheme.fieldSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityValue(value.contains("—") ? "unavailable" : value)
    }
}

// MARK: - Graph

private struct GraphPage: View {
    let numbers: BrewNumbers
    let samples: [BrewSample]
    let layout: ScreenLayout
    @Binding var selectedTime: TimeInterval?
    let editDose: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if layout.style == .wide {
            Columns(layout: layout, share: 0.36) {
                VStack(alignment: .leading, spacing: 12 * layout.zoom) {
                    WeightReadout(numbers: numbers, size: 120 * layout.zoom, goalFont: .title3, goal: numbers.unit, alignment: .leading)
                    time(size: 52 * layout.zoom)
                    RatioButton(ratio: numbers.ratio, size: 44 * layout.zoom, action: editDose)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
            } trailing: {
                graph.padding(.vertical, 12)
            }
        } else if layout.style == .short {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    WeightReadout(numbers: numbers, size: 88, goalFont: .body, goal: numbers.unit, alignment: .leading)
                    HStack(spacing: 16) {
                        time(size: 28)
                        RatioButton(ratio: numbers.ratio, size: 28, action: editDose)
                    }
                }
                .frame(width: 220, alignment: .leading)
                graph
            }
            .padding(.leading, 24).padding(.vertical, 4)
            .frame(maxHeight: .infinity)
        } else if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 12) {
                WeightReadout(numbers: numbers, size: 110, goalFont: .title2, goal: numbers.unit, alignment: .leading)
                time(size: 42)
                RatioButton(ratio: numbers.ratio, size: 34, action: editDose)
                graph.frame(height: 560).padding(.horizontal, -24)
            }
            .padding(24)
        } else {
            VStack(spacing: 16) {
                HStack(alignment: .top) {
                    WeightReadout(numbers: numbers, size: 96 * layout.zoom, goalFont: .body, goal: numbers.unit, alignment: .leading)
                        .frame(maxWidth: 230 * layout.zoom, alignment: .leading)
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 0) {
                        time(size: 42 * layout.zoom)
                        RatioButton(ratio: numbers.ratio, size: 30 * layout.zoom, action: editDose)
                    }
                }
                .padding(.horizontal, 24)
                graph
            }
            .padding(.top, 8).padding(.bottom, 8)
        }
    }

    private var graph: some View {
        BrewGraph(samples: samples, target: numbers.isOunces ? nil : numbers.target, selectedTime: $selectedTime)
    }

    private func time(size: Double) -> some View {
        Text(numbers.elapsed).font(.numeral(size)).lineLimit(1).minimumScaleFactor(0.5)
            .accessibilityLabel("shot time")
            .accessibilityValue(numbers.elapsed.contains("—") ? "unavailable" : numbers.elapsed)
    }
}

// MARK: - Controls

private struct ControlPanel: View {
    let scale: ScaleController
    let layout: ScreenLayout
    let connect: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Below a fold the controls have half the screen to themselves.
    private var fillsHalf: Bool { layout.foldDown != nil }

    var body: some View {
        (layout.style == .short ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 8))) {
            if scale.isConnected {
                buttons
                if scale.autoEnabled { AutoPicker(scale: scale).frame(maxWidth: layout.style == .short ? 220 : .infinity) }
            } else {
                Button("connect", action: connect)
                    .buttonStyle(CalmButtonStyle(prominent: true, height: buttonHeight))
                    .padding(.leading, layout.foldAcross.map { $0.upperBound } ?? 0)
                    .accessibilityIdentifier("connectButton")
            }
        }
        .frame(maxWidth: layout.style == .short || layout.foldAcross != nil ? .infinity : 720)
        .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 8 + layout.controlsLift)
        .frame(maxWidth: .infinity, maxHeight: fillsHalf ? .infinity : nil)
        // In landscape the panel also has to reach the left and right edges.
        .background(CalmTheme.canvas.ignoresSafeArea(edges: [.bottom, .horizontal]))
        .overlay(alignment: .bottom) {
            if layout.showsMadeBy {
                MadeBy()
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .frame(height: layout.roomBelowControls)
                    // Starts right under the buttons, inside the panel's bottom padding.
                    .offset(y: layout.roomBelowControls - 8 - layout.controlsLift)
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 12) {
                tare
                HStack(spacing: 12) { timer; reset }
            }
        } else {
            HStack(spacing: 12) {
                // Tare sits before a fold and the timer after it. The fold is
                // not always in the middle, as toolbars can take one side.
                tare.frame(width: layout.foldAcross.map { max($0.lowerBound - 48, 0) })
                    .frame(maxWidth: layout.foldAcross == nil ? .infinity : nil)
                if let fold = layout.foldAcross { Color.clear.frame(width: fold.upperBound - fold.lowerBound + 24, height: 1) }
                HStack(spacing: 12) { timer; reset }.frame(maxWidth: .infinity)
            }
        }
    }

    private var buttonHeight: Double { fillsHalf ? 112 : (layout.style == .short ? 56 : 56 * min(max(layout.zoom, 1), 1.3)) }

    private var tare: some View {
        Button("tare") { scale.perform(.tare) }
            .buttonStyle(CalmButtonStyle(height: buttonHeight)).disabled(!scale.canControl)
            .accessibilityHint("sets the scale's current weight to zero")
            .accessibilityIdentifier("tareButton")
    }

    private var timer: some View {
        let running = scale.snapshot.timerState == .running
        return Button { scale.perform(running ? .pause : .start) } label: {
            Image(systemName: running ? "pause.fill" : "play.fill")
        }
        .buttonStyle(CalmButtonStyle(prominent: true, height: buttonHeight))
        .disabled(running ? !scale.canControlTimer : !scale.canStartTimer)
        .accessibilityLabel(running ? "pause timer" : "start timer")
        .accessibilityIdentifier("timerButton")
    }

    private var reset: some View {
        Button { scale.perform(.reset) } label: { Image(systemName: "arrow.counterclockwise") }
            .buttonStyle(CalmButtonStyle(height: buttonHeight)).disabled(!scale.canControlTimer)
            .accessibilityLabel("reset timer")
            .accessibilityIdentifier("resetTimerButton")
    }
}

/// Who makes the app, quietly between the buttons and the home indicator.
private struct MadeBy: View {
    @ScaledMetric(relativeTo: .footnote) private var bird = 13.0

    var body: some View {
        HStack(spacing: 7) {
            LittleCommonsBird()
                .stroke(style: StrokeStyle(lineWidth: bird * LittleCommonsBird.line, lineCap: .round, lineJoin: .round))
                .frame(width: bird * LittleCommonsBird.aspect, height: bird)
            Text("by little commons").font(.footnote).lineLimit(1).fixedSize()
        }
        .foregroundStyle(CalmTheme.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("by little commons")
        .accessibilityAddTraits(.isStaticText)
    }
}

private struct AutoPicker: View {
    let scale: ScaleController

    private var canChoose: Bool { scale.autoSelected || (scale.canControlTimer && scale.snapshot.unit == .grams) }

    var body: some View {
        HStack(spacing: 12) {
            Text("auto")
            Spacer(minLength: 8)
            Picker("auto", selection: Binding<AutoBrewMode?>(
                get: { scale.autoSelected ? scale.autoMode : nil },
                set: { scale.selectAutoMode($0) }
            )) {
                Text("off").tag(Optional<AutoBrewMode>.none)
                Text("pour-over").tag(Optional.some(AutoBrewMode.pourOver)).disabled(!canChoose)
                Text("espresso").tag(Optional.some(AutoBrewMode.espresso)).disabled(!canChoose)
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel("auto brew mode")
            .accessibilityIdentifier("autoBrewPicker")
        }
        .font(.body)
        .frame(maxWidth: .infinity, minHeight: 44)
    }
}
