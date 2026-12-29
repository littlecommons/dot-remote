import ScaleCore
import SwiftUI

struct WatchBrewScreen: View {
    let scale: ScaleController
    let handoff: ScaleHandoff
    @State private var showingScale = false
    @State private var showingDose = false

    var body: some View {
        NavigationStack {
            Group {
                if scale.isConnected {
                    // With the wrist down, views only refresh on a schedule.
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        WatchReadings(scale: scale) { showingDose = true }
                    }
                } else {
                    WatchDisconnected(scale: scale, handoff: handoff) { showingScale = true }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("scale", systemImage: "antenna.radiowaves.left.and.right") { showingScale = true }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(CalmPalette.ink)
                        .accessibilityIdentifier("connectionButton")
                }
            }
            .sheet(isPresented: $showingScale) { WatchScaleScreen(scale: scale, handoff: handoff) }
            .sheet(isPresented: $showingDose) { WatchDoseScreen(scale: scale) }
            .onChange(of: scale.isConnected) { _, connected in if connected { showingScale = false } }
        }
    }
}

struct WatchReadings: View {
    let scale: ScaleController
    let editDose: () -> Void
    @Environment(\.isLuminanceReduced) private var dimmed

    private var isOunces: Bool { scale.snapshot.unit == .ounces }
    private var weight: String {
        guard let value = scale.displayedWeight else { return "—" }
        return value.formatted(.number.precision(.fractionLength(isOunces ? 2 : 1)))
    }
    private var elapsed: String {
        guard let value = scale.snapshot.elapsedSeconds(at: scale.now) else { return "—:—" }
        return String(format: "%d:%02d", Int(value) / 60, Int(value) % 60)
    }
    private var ratio: String {
        scale.currentRatio.map { "1 : " + $0.formatted(.number.precision(.fractionLength(2))) } ?? "1 : —"
    }
    private var target: Double? { scale.brew.recipe?.targetYieldGrams }
    private var progress: Double {
        guard let target, let yield = scale.brew.freshYield(at: scale.now) else { return 0 }
        return min(max(yield / target, 0), 1)
    }
    private var note: String {
        if let message = scale.message { return message }
        if isOunces { return "ratio needs grams" }
        guard let target else { return "set dose" }
        if progress >= 1 { return "target reached" }
        if scale.brew.preparation == .needsTare { return "tare to track ratio" }
        return "to " + target.formatted(.number.precision(.fractionLength(0...1))) + " g"
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(weight)
                    .font(.system(size: 52, design: .serif)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(isOunces ? "oz" : "g").font(.body).foregroundStyle(CalmPalette.secondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("weight")
            .accessibilityValue(weight == "—" ? "unavailable" : "\(weight) \(isOunces ? "ounces" : "grams")")

            Button(action: editDose) {
                VStack(spacing: 4) {
                    HStack {
                        Text(ratio)
                        Spacer(minLength: 8)
                        Text(elapsed).accessibilityLabel("shot time").accessibilityValue(elapsed)
                    }
                    .font(.system(.title3, design: .serif)).monospacedDigit()
                    ProgressView(value: progress).tint(CalmPalette.accent).accessibilityHidden(true)
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(progress >= 1 ? CalmPalette.accent : CalmPalette.secondary)
                        .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("set the coffee dose and ratio")
            .accessibilityIdentifier("recipeButton")

            Spacer(minLength: 0)
            controls.opacity(dimmed ? 0.4 : 1)
        }
        .foregroundStyle(CalmPalette.ink)
        .padding(.horizontal, 6)
    }

    private var controls: some View {
        let running = scale.snapshot.timerState == .running
        let canUseTimer = running ? scale.canControlTimer : scale.canStartTimer
        return HStack(spacing: 6) {
            Button { scale.perform(.tare) } label: { Text("tare").frame(maxWidth: .infinity, minHeight: 40) }
                .background(CalmPalette.surface, in: Capsule())
                .opacity(scale.canControl ? 1 : 0.5).disabled(!scale.canControl)
                .accessibilityIdentifier("tareButton")
            Button { scale.perform(running ? .pause : .start) } label: {
                Image(systemName: running ? "pause.fill" : "play.fill").frame(maxWidth: .infinity, minHeight: 40)
            }
            .background(CalmPalette.buttonFill, in: Capsule())
            .opacity(canUseTimer ? 1 : 0.5).disabled(!canUseTimer)
            .accessibilityLabel(running ? "pause timer" : "start timer")
            .accessibilityIdentifier("timerButton")
            Button { scale.perform(.reset) } label: {
                Image(systemName: "arrow.counterclockwise").frame(maxWidth: .infinity, minHeight: 40)
            }
            .background(CalmPalette.surface, in: Capsule())
            .opacity(scale.canControlTimer ? 1 : 0.5).disabled(!scale.canControlTimer)
            .accessibilityLabel("reset timer")
            .accessibilityIdentifier("resetTimerButton")
        }
        .font(.headline)
        .buttonStyle(.plain)
    }
}

struct WatchDisconnected: View {
    let scale: ScaleController
    let handoff: ScaleHandoff
    let connect: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text(scale.status).font(.headline).foregroundStyle(CalmPalette.ink)
            Text(guidance).font(.footnote).foregroundStyle(CalmPalette.secondary)
            Spacer(minLength: 0)
            Button("connect", action: connect)
                .buttonStyle(.borderedProminent).tint(CalmPalette.buttonFill)
        }
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 6)
    }

    private var guidance: String {
        if handoff.inUseElsewhere { return "your iphone is using the scale. leave dot remote there first." }
        if let message = scale.message, message != scale.status { return message }
        return "wake your scale and close other scale apps."
    }
}
