import Accessibility
import ScaleCore
import SwiftUI

/// Weight above, flow below, on one time line. Drag across it to read a moment.
struct BrewGraph: View {
    let samples: [BrewSample]
    let target: Double?
    @Binding var selectedTime: TimeInterval?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { box in
            let plot = GraphLayout(samples: samples, target: target, size: box.size, largeText: typeSize.isAccessibilitySize)
            Canvas { context, _ in draw(plot, in: &context) }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: typeSize.isAccessibilitySize ? 12 : 0)
                        .onChanged { selectedTime = samples.isEmpty ? nil : plot.time(at: $0.location.x) }
                        .onEnded { _ in selectedTime = nil }
                )
        }
        .overlay {
            if samples.isEmpty {
                Text("the graph starts with the timer,\nor when coffee starts to flow.")
                    .font(.callout).foregroundStyle(CalmTheme.fieldSecondary).multilineTextAlignment(.center)
                    .padding(.bottom, 60)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("weight and flow over time")
        .accessibilityValue(summary)
        .accessibilityChartDescriptor(BrewChartDescriptor(samples: samples))
        .accessibilityIdentifier("brewGraph")
    }

    private var summary: String {
        guard let last = samples.last else { return "no brew yet" }
        let weight = last.grams.formatted(.number.precision(.fractionLength(1)))
        let reached = target.map { ", target \($0.formatted(.number.precision(.fractionLength(0...1)))) grams" } ?? ""
        return "\(weight) grams after \(Int(last.time)) seconds" + reached
    }

    private func draw(_ plot: GraphLayout, in context: inout GraphicsContext) {
        let label = Font.system(.footnote, design: .serif).monospacedDigit()
        func text(_ string: String, _ font: Font = label, _ color: Color = CalmTheme.fieldSecondary) -> Text {
            Text(string).font(font).foregroundStyle(color)
        }
        func line(y: Double, _ color: Color, _ style: StrokeStyle) {
            context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: plot.size.width, y: y)) },
                           with: .color(color), style: style)
        }

        for grams in plot.gramTicks {
            line(y: plot.y(grams: grams), CalmTheme.track, StrokeStyle(lineWidth: 1))
            if grams > 0 {
                context.draw(text("\(Int(grams)) g"), at: CGPoint(x: plot.leading, y: plot.y(grams: grams) - 3), anchor: .bottomLeading)
            }
        }
        line(y: plot.flowPanel.maxY, CalmTheme.track, StrokeStyle(lineWidth: 1))
        for second in plot.timeTicks {
            let isFirst = second == 0
            context.draw(text(plot.label(second)), at: CGPoint(x: plot.x(second), y: plot.flowPanel.maxY + 6), anchor: isFirst ? .topLeading : .top)
        }

        var area = context
        area.clip(to: Path(plot.weightPanel))
        for segment in plot.segments {
            guard let first = segment.first, let last = segment.last else { continue }
            var fill = plot.path(segment) { plot.y(grams: $0.grams) }
            fill.addLine(to: CGPoint(x: plot.x(last.time), y: plot.y(grams: 0)))
            fill.addLine(to: CGPoint(x: plot.x(first.time), y: plot.y(grams: 0)))
            area.fill(fill, with: .color(CalmTheme.track))
        }

        if let target {
            let y = plot.y(grams: target)
            line(y: y, CalmTheme.fieldSecondary, StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            context.draw(text("target \(target.formatted(.number.precision(.fractionLength(0...1)))) g", .system(.subheadline, design: .serif)),
                         at: CGPoint(x: plot.leading, y: y - 4), anchor: .bottomLeading)
        }

        let shown = selectedTime.flatMap(plot.sample(nearest:)) ?? samples.last
        let captionY = plot.flowPanel.minY - 6
        context.draw(text("flow, g/s", .system(.subheadline, design: .serif)), at: CGPoint(x: plot.leading, y: captionY), anchor: .bottomLeading)
        if let shown {
            context.draw(text(shown.gramsPerSecond.formatted(.number.precision(.fractionLength(1))),
                              .system(.title3, design: .serif, weight: .medium).monospacedDigit(), CalmTheme.ink),
                         at: CGPoint(x: plot.size.width - plot.trailing, y: captionY), anchor: .bottomTrailing)
        }

        var flowArea = context
        flowArea.clip(to: Path(plot.flowPanel.insetBy(dx: 0, dy: -2)))
        for segment in plot.segments {
            area.stroke(plot.path(segment) { plot.y(grams: $0.grams) }, with: .color(CalmTheme.accent),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            flowArea.stroke(plot.path(segment) { plot.y(flow: $0.gramsPerSecond) }, with: .color(CalmTheme.accent),
                            style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
        }

        guard let shown else { return }
        let x = plot.x(shown.time)
        if selectedTime != nil {
            context.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: plot.flowPanel.maxY)) },
                           with: .color(CalmTheme.fieldSecondary), lineWidth: 1)
        }
        for (y, radius) in [(plot.y(grams: shown.grams), 6.0), (plot.y(flow: shown.gramsPerSecond), 5.0)] {
            let dot = Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            context.fill(dot, with: .color(CalmTheme.accent))
            context.stroke(dot, with: .color(CalmTheme.field), lineWidth: 2)
        }
    }
}

/// Turns readings into positions. Built once for each redraw.
private struct GraphLayout {
    let samples: [BrewSample]
    let size: CGSize
    let leading = 20.0
    let trailing = 24.0
    let weightPanel: CGRect
    let flowPanel: CGRect
    let segments: [[BrewSample]]
    let gramTicks: [Double]
    let timeTicks: [Double]
    private let mostGrams: Double
    private let mostFlow: Double
    private let span: Double

    init(samples: [BrewSample], target: Double?, size: CGSize, largeText: Bool) {
        self.samples = samples
        self.size = size
        let isShort = size.height < 260
        let axis = largeText ? 44.0 : (isShort ? 22 : 26), caption = largeText ? 64.0 : (isShort ? 26 : 40)
        let flowHeight = min(max(84, size.height * 0.14), max(size.height * 0.17, 28))
        flowPanel = CGRect(x: 0, y: size.height - axis - flowHeight, width: size.width, height: flowHeight)
        weightPanel = CGRect(x: 0, y: 0, width: size.width, height: max(flowPanel.minY - caption, 1))

        // A knock on the scale is a few readings. It should not set the height.
        func usual(_ values: [Double]) -> Double {
            values.isEmpty ? 0 : values.sorted()[Int(Double(values.count - 1) * 0.98)]
        }
        let grams = max(usual(samples.map(\.grams)), samples.last?.grams ?? 0)
        // The target's label sits above its line and has to fit too.
        let labelHeight = largeText ? 48.0 : 24
        let headroom = max(1.2, weightPanel.height / max(weightPanel.height - labelHeight, 1))
        mostGrams = max((target ?? 0) * min(headroom, 2), grams * 1.15, 10)
        mostFlow = max(usual(samples.map(\.gramsPerSecond)) * 1.15, 3)

        let step = Self.step(for: mostGrams / 3, from: [5, 10, 20, 50, 100, 200, 500, 1000])
        // Leave room for the target's own label.
        let clearance = mostGrams * min(labelHeight * 1.1 / weightPanel.height, 0.5)
        gramTicks = stride(from: 0, to: mostGrams, by: step).filter { tick in
            tick == 0 || target.map { abs($0 - tick) > clearance } ?? true
        }
        span = max(40, (((samples.last?.time ?? 0) + 4) / 10).rounded(.up) * 10)
        let every = Self.step(for: span / (largeText ? 3 : 6), from: [10, 20, 30, 60, 120, 300, 600])
        timeTicks = Array(stride(from: 0, through: span, by: every))

        segments = samples.reduce(into: []) { result, sample in
            if sample.startsSegment || result.isEmpty { result.append([sample]) }
            else { result[result.count - 1].append(sample) }
        }
    }

    private static func step(for ideal: Double, from choices: [Double]) -> Double {
        choices.first { $0 >= ideal * 0.99 } ?? choices[choices.count - 1]
    }

    func x(_ time: Double) -> Double { leading + time / span * (size.width - leading - trailing) }
    func y(grams: Double) -> Double { weightPanel.maxY - grams / mostGrams * weightPanel.height }
    func y(flow: Double) -> Double { flowPanel.maxY - min(flow, mostFlow) / mostFlow * flowPanel.height }
    func time(at x: Double) -> Double {
        min(max((x - leading) / (size.width - leading - trailing) * span, 0), samples.last?.time ?? 0)
    }
    func label(_ second: Double) -> String {
        if second == 0 { return "0 s" }
        guard span > 120 else { return "\(Int(second))" }
        return String(format: "%d:%02d", Int(second) / 60, Int(second) % 60)
    }
    func sample(nearest time: Double) -> BrewSample? { samples.nearest(to: time) }

    func path(_ segment: [BrewSample], y: (BrewSample) -> Double) -> Path {
        Path { path in path.addLines(segment.map { CGPoint(x: x($0.time), y: y($0)) }) }
    }
}

private struct BrewChartDescriptor: AXChartDescriptorRepresentable {
    let samples: [BrewSample]

    func makeChartDescriptor() -> AXChartDescriptor {
        // Enough points to hear the shape of the curve.
        let every = max(1, samples.count / 100)
        let points = samples.enumerated().filter { $0.offset.isMultiple(of: every) }.map(\.element)
        let most = max(points.map(\.grams).max() ?? 0, 1), least = min(points.map(\.grams).min() ?? 0, 0)
        return AXChartDescriptor(
            title: "weight over time", summary: nil,
            xAxis: AXNumericDataAxisDescriptor(title: "time", range: 0...max(samples.last?.time ?? 1, 1), gridlinePositions: []) {
                "\(Int($0)) seconds"
            },
            yAxis: AXNumericDataAxisDescriptor(title: "weight", range: least...most, gridlinePositions: []) {
                "\($0.formatted(.number.precision(.fractionLength(1)))) grams"
            },
            additionalAxes: [],
            series: [AXDataSeriesDescriptor(name: "weight", isContinuous: true,
                                            dataPoints: points.map { AXDataPoint(x: $0.time, y: $0.grams) })])
    }
}
