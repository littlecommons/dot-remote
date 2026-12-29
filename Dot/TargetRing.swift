import ScaleCore
import SwiftUI

/// Fills towards the target. Past it, a second ring in the color of the empty
/// track goes around on top, narrower so the full ring still shows behind it.
struct TargetRing: View {
    /// Nil when nothing is being measured against a target.
    let progress: TargetProgress?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What is drawn. Animated by itself, so a change of layout never makes the
    /// ring slide or grow into place.
    @State private var shown: TargetProgress?

    /// Proportions of the drawn ring, as shares of its width.
    static let lineWidth = 0.084
    private static let overWidth = 0.040

    var body: some View {
        GeometryReader { box in
            let side = min(box.size.width, box.size.height)
            ZStack {
                Circle().stroke(CalmTheme.track, lineWidth: side * Self.lineWidth)
                lap(shown?.filled ?? 0, CalmTheme.accent, side * Self.lineWidth)
                lap(shown?.over ?? 0, CalmTheme.track, side * Self.overWidth)
            }
            .padding(side * Self.lineWidth / 2)
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .onChange(of: progress, initial: true) { old, new in
            withAnimation(reduceMotion || old == new ? nil : .linear(duration: 0.2)) { shown = new }
        }
        .accessibilityHidden(true)
    }

    private func lap(_ share: Double, _ color: Color, _ width: Double) -> some View {
        Circle()
            .trim(from: 0, to: share)
            .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
            .rotationEffect(.degrees(-90))
            // A round cap would show as a dot before there is anything to show.
            .opacity(share > 0.001 ? 1 : 0)
    }
}
