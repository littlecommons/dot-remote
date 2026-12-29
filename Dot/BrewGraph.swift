import Accessibility
import ScaleCore
import SwiftUI

/// Weight above, flow below, on one time line. Drag across it to read a moment.
struct BrewGraph: View {
    let samples: [BrewSample]
    let target: Double?
    @Binding var selectedTime: TimeInterval?
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The height of a line of axis numbers. Everything around them follows it.
    @ScaledMetric(relativeTo: .footnote) private var labelHeight = 16.0
    /// Where the finger is. Clears itself even when iOS interrupts the drag.
    @GestureState private var finger: Double?

    var body: some View {
        GeometryReader { box in
            let plot = GraphLayout(samples: samples, target: target, size: box.size, labelHeight: labelHeight)
            Canvas { context, _ in draw(plot, in: &context) }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: typeSize.isAccessibilitySize ? 12 : 0)
                        .updating($finger) { drag, finger, _ in finger = drag.location.x }
                )
                .onChange(of: finger) { selectedTime = samples.isEmpty ? nil : finger.map(plot.time(at:)) }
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
        func line(from start: CGPoint, to end: CGPoint, _ color: Color, _ style: StrokeStyle = StrokeStyle(lineWidth: 1)) {
            context.stroke(Path { $0.move(to: start); $0.addLine(to: end) }, with: .color(color), style: style)
        }

        for panel in [plot.weight, plot.flow] {
            let area = panel.area
            for second in plot.timeTicks {
                line(from: CGPoint(x: plot.x(second), y: area.minY), to: CGPoint(x: plot.x(second), y: area.maxY), CalmTheme.track.opacity(0.6))
            }
            for value in panel.axis.ticks {
                let y = panel.y(value)
                // Starts after the target's label where it would run through it.
                let isBehindLabel = panel.showsTarget && target.map { value > $0 && panel.y($0) - y < labelHeight * 1.5 } ?? false
                line(from: CGPoint(x: area.minX + (isBehindLabel ? labelHeight * 6 : 0), y: y), to: CGPoint(x: area.maxX, y: y), CalmTheme.track)
                context.draw(text(panel.label(value)), at: CGPoint(x: area.minX - 8, y: y), anchor: .trailing)
            }
            // The two axes themselves.
            line(from: CGPoint(x: area.minX, y: area.minY), to: CGPoint(x: area.minX, y: area.maxY), CalmTheme.fieldSecondary)
            line(from: CGPoint(x: area.minX, y: area.maxY), to: CGPoint(x: area.maxX, y: area.maxY), CalmTheme.fieldSecondary)
            guard panel.showsTime else { continue }
            for second in plot.timeTicks {
                context.draw(text(plot.label(second)), at: CGPoint(x: plot.x(second), y: area.maxY + plot.timeGap), anchor: .top)
            }
        }

        let weightLine = plot.path(plot.weight, plot.weightCurves), flowLine = plot.path(plot.flow, plot.flowCurves)
        var weightArea = context
        weightArea.clip(to: Path(plot.weight.area.insetBy(dx: -2, dy: -2)))
        weightArea.fill(plot.path(plot.weight, plot.weightCurves, closed: true), with: .color(CalmTheme.track))

        let caption = Font.system(.subheadline, design: .serif)
        if let target {
            let y = plot.weight.y(target)
            line(from: CGPoint(x: plot.weight.area.minX, y: y), to: CGPoint(x: plot.weight.area.maxX, y: y),
                 CalmTheme.fieldSecondary, StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            context.draw(text("target \(target.formatted(.number.precision(.fractionLength(0...1)))) g", caption),
                         at: CGPoint(x: plot.weight.area.minX + 8, y: y - 3), anchor: .bottomLeading)
        }

        let shown = selectedTime.flatMap(samples.nearest(to:)) ?? samples.last
        context.draw(text("weight, g", caption), at: CGPoint(x: plot.edge, y: plot.weight.captionY), anchor: .leading)
        context.draw(text("flow, g/s", caption), at: CGPoint(x: plot.edge, y: plot.flow.captionY), anchor: .leading)
        if let shown {
            context.draw(text(shown.gramsPerSecond.formatted(.number.precision(.fractionLength(1))),
                              .system(.title3, design: .serif, weight: .medium).monospacedDigit(), CalmTheme.ink),
                         at: CGPoint(x: plot.flow.area.maxX, y: plot.flow.captionY), anchor: .trailing)
        }

        weightArea.stroke(weightLine, with: .color(CalmTheme.accent), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        var flowArea = context
        flowArea.clip(to: Path(plot.flow.area.insetBy(dx: -2, dy: -2)))
        flowArea.stroke(flowLine, with: .color(CalmTheme.accent), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

        guard let shown else { return }
        let x = plot.x(shown.time)
        if selectedTime != nil {
            for area in [plot.weight.area, plot.flow.area] {
                line(from: CGPoint(x: x, y: area.minY), to: CGPoint(x: x, y: area.maxY), CalmTheme.ink)
            }
        }
        for (panel, curves, radius) in [(plot.weight, plot.weightCurves, 6.0), (plot.flow, plot.flowCurves, 5.0)] {
            guard let value = curves.last(where: { ($0.points.first?.time ?? 0) <= shown.time })?.value(at: shown.time) else { continue }
            let y = panel.y(value)
            let dot = Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            context.fill(dot, with: .color(CalmTheme.accent))
            context.stroke(dot, with: .color(CalmTheme.field), lineWidth: 2)
        }
    }
}

/// Turns readings into positions. Built once for each redraw.
private nonisolated struct GraphLayout {
    /// One of the two graphs, with its own numbers up the side.
    nonisolated struct Panel {
        let area: CGRect
        let axis: AxisScale
        /// The middle of the line of text above the graph.
        let captionY: Double
        let showsTime: Bool
        var showsTarget = false

        /// Knocks can go past the top, but never far outside.
        func y(_ value: Double) -> Double { area.maxY - min(max(value, 0) / axis.top, 1.2) * area.height }
        func label(_ value: Double) -> String { value.formatted(.number.grouping(.never).precision(.fractionLength(axis.step < 1 ? 1 : 0))) }
    }

    /// The space kept free at the sides of the screen.
    let edge = 24.0
    /// Between a graph and the times under it.
    let timeGap: Double
    let weight: Panel
    let flow: Panel
    let weightCurves: [SmoothCurve]
    let flowCurves: [SmoothCurve]
    let timeTicks: [Double]
    private let latest: Double
    private let span: Double

    init(samples: [BrewSample], target: Double?, size: CGSize, labelHeight: Double) {
        timeGap = labelHeight * 0.36
        // A phone on its side has no room to repeat the time or name the weight.
        let isShort = size.height < 260
        let caption = labelHeight * 1.9, time = labelHeight + timeGap
        let top = isShort ? labelHeight * 0.6 : caption
        let room = max(size.height - top - caption - time * (isShort ? 1 : 2) - 4, 2)
        let flowHeight = room * (isShort ? 0.4 : 0.3), weightHeight = room - flowHeight

        let grams = Self.most(samples.map(\.grams)), rate = Self.most(samples.map(\.gramsPerSecond))
        // The target's label sits above its line and has to fit too.
        let headroom = min(weightHeight / max(weightHeight - labelHeight * 1.4, 1), 2)
        func axis(_ value: Double, _ height: Double, spacing: Double) -> AxisScale {
            AxisScale(covering: value, intervals: min(max(Int(height / (labelHeight * spacing)), 1), 8))
        }
        let weightAxis = axis(max((target ?? 0) * headroom, grams, 10), weightHeight, spacing: isShort ? 1.25 : 1.9)
        let flowAxis = axis(max(rate, 3), flowHeight, spacing: 1.25)

        let digits = max(3, Self.digits(weightAxis), Self.digits(flowAxis))
        let left = edge + Double(digits) * labelHeight * 0.5 + 8, width = max(size.width - left - edge, 1)
        weight = Panel(area: CGRect(x: left, y: top, width: width, height: weightHeight), axis: weightAxis,
                       captionY: isShort ? -100 : caption * 0.4, showsTime: !isShort, showsTarget: true)
        let flowTop = size.height - 4 - time - flowHeight
        flow = Panel(area: CGRect(x: left, y: flowTop, width: width, height: flowHeight), axis: flowAxis,
                     captionY: flowTop - caption * 0.58, showsTime: true)

        latest = samples.last?.time ?? 0
        let span = max(40, ((latest + 4) / 10).rounded(.up) * 10)
        self.span = span
        let steps: [Double] = [10, 20, 30, 60, 120, 300, 600, 1200]
        let fits = max(width / (labelHeight * (span > 120 ? 3.2 : 2.6)), 1)
        let every = steps.first { span / $0 <= fits } ?? steps[steps.count - 1]
        timeTicks = Array(stride(from: 0, through: span, by: every))

        let segments: [ArraySlice<BrewSample>] = samples.indices.filter { $0 == 0 || samples[$0].startsSegment }
            .reduce(into: []) { result, start in
                let end = samples[(start + 1)...].firstIndex(where: \.startsSegment) ?? samples.count
                result.append(samples[start..<end])
            }
        let spacing = max(0.5, 5 * span / width)
        weightCurves = segments.map { part in
            SmoothCurve(part.map { ($0.time, max($0.grams, 0)) }, spacing: spacing, noise: max(weightAxis.top * 0.012, 0.3))
        }
        flowCurves = segments.map { part in
            SmoothCurve(part.map { ($0.time, $0.gramsPerSecond) }, spacing: spacing, noise: max(flowAxis.top * 0.05, 0.3))
        }
    }

    /// The largest value, unless it was only a knock on the scale.
    private static func most(_ values: [Double]) -> Double {
        guard let most = values.max() else { return 0 }
        let usual = max(values.sorted()[Int(Double(values.count - 1) * 0.97)], values[values.count - 1])
        return most > usual * 3 && usual > 1 ? usual * 1.1 : most
    }

    private static func digits(_ axis: AxisScale) -> Int { axis.top.formatted(.number.grouping(.never).precision(.fractionLength(0))).count }

    func x(_ time: Double) -> Double { weight.area.minX + time / span * weight.area.width }
    func time(at x: Double) -> Double { min(max((x - weight.area.minX) / weight.area.width * span, 0), latest) }
    func label(_ second: Double) -> String {
        guard span > 120 else { return second == 0 ? "0 s" : "\(Int(second))" }
        return String(format: "%d:%02d", Int(second) / 60, Int(second) % 60)
    }

    /// The smooth line, or the area under it.
    func path(_ panel: Panel, _ curves: [SmoothCurve], closed: Bool = false) -> Path {
        Path { path in
            for curve in curves {
                guard let first = curve.points.first, let last = curve.points.last else { continue }
                func point(_ time: Double, _ value: Double) -> CGPoint { CGPoint(x: x(time), y: panel.y(value)) }
                path.move(to: point(first.time, first.value))
                for (a, b) in zip(curve.points, curve.points.dropFirst()) {
                    let third = (b.time - a.time) / 3
                    path.addCurve(to: point(b.time, b.value), control1: point(a.time + third, a.value + a.slope * third),
                                  control2: point(b.time - third, b.value - b.slope * third))
                }
                if closed {
                    path.addLine(to: point(last.time, 0))
                    path.addLine(to: point(first.time, 0))
                    path.closeSubpath()
                } else if curve.points.count == 1 {
                    path.addLine(to: point(first.time, first.value))
                }
            }
        }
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
