import ActivityKit
import SwiftUI
import WidgetKit

@main
struct DotActivityBundle: WidgetBundle {
    var body: some Widget { BrewLiveActivity() }
}

struct BrewLiveActivity: Widget {
    var body: some WidgetConfiguration {
        if #available(iOS 18.0, *) {
            return configuration.supplementalActivityFamilies([.small])
        } else {
            return configuration
        }
    }

    private var configuration: ActivityConfiguration<BrewActivityAttributes> {
        ActivityConfiguration(for: BrewActivityAttributes.self) { context in
            Group {
                if #available(iOS 18.0, *) { AdaptiveBrewView(state: context.state, isStale: context.isStale) }
                else { LockScreenBrewView(state: context.state, isStale: context.isStale) }
            }
            .activityBackgroundTint(CalmPalette.canvas)
            .activitySystemActionForegroundColor(CalmPalette.ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    WeightText(state: context.state, isStale: context.isStale, font: .title).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ElapsedText(state: context.state, isStale: context.isStale).font(.title).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if !context.isStale, let ratio = context.state.ratioText {
                        Text(ratio).font(.body.monospacedDigit()).foregroundStyle(CalmPalette.secondary)
                    }
                }
            } compactLeading: {
                WeightText(state: context.state, isStale: context.isStale, font: .body)
            } compactTrailing: {
                ElapsedText(state: context.state, isStale: context.isStale).frame(maxWidth: 52)
            } minimal: {
                ElapsedText(state: context.state, isStale: context.isStale).font(.caption2).minimumScaleFactor(0.6)
            }
            .keylineTint(CalmPalette.accent)
        }
    }
}

@available(iOS 18.0, *)
private struct AdaptiveBrewView: View {
    @Environment(\.activityFamily) private var family
    let state: BrewActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        if family == .small { WatchBrewView(state: state, isStale: isStale) }
        else { LockScreenBrewView(state: state, isStale: isStale) }
    }
}

struct LockScreenBrewView: View {
    let state: BrewActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                WeightText(state: state, isStale: isStale, font: .system(size: 40, design: .rounded))
                Text(isStale ? "open dot remote to reconnect" : state.ratioText ?? "weight")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(CalmPalette.secondary)
            }
            Spacer(minLength: 16)
            VStack(alignment: .trailing, spacing: 2) {
                ElapsedText(state: state, isStale: isStale).font(.system(size: 40, design: .rounded))
                Text("shot time").font(.subheadline).foregroundStyle(CalmPalette.secondary)
            }
        }
        .foregroundStyle(CalmPalette.ink)
        .padding(16)
    }
}

/// The Smart Stack card on Apple Watch. The timer leads because the system may
/// deliver weight updates late.
struct WatchBrewView: View {
    let state: BrewActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            ElapsedText(state: state, isStale: isStale, alignment: .leading).font(.system(.title, design: .rounded))
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                WeightText(state: state, isStale: isStale, font: .body)
                if !isStale, let ratio = state.ratioText {
                    Text(ratio).font(.caption2.monospacedDigit()).foregroundStyle(CalmPalette.secondary)
                }
            }
        }
        .foregroundStyle(CalmPalette.ink)
        .padding(.horizontal, 8)
    }
}

struct WeightText: View {
    let state: BrewActivityAttributes.ContentState
    let isStale: Bool
    let font: Font

    var body: some View {
        (Text(isStale ? "—" : state.weightText).font(font.monospacedDigit())
         + Text(" " + state.unitText).font(.caption).foregroundStyle(CalmPalette.secondary))
            .lineLimit(1).minimumScaleFactor(0.6)
            .accessibilityLabel("weight")
            .accessibilityValue(isStale || state.weight == nil ? "unavailable" : "\(state.weightText) \(state.isOunces ? "ounces" : "grams")")
    }
}

struct ElapsedText: View {
    let state: BrewActivityAttributes.ContentState
    let isStale: Bool
    var alignment: TextAlignment = .trailing

    var body: some View {
        Group {
            if isStale { Text("—:—") }
            else if let startedAt = state.startedAt {
                // The scale's timer stops at one hour, so the count does too.
                Text(timerInterval: startedAt...startedAt.addingTimeInterval(3600), countsDown: false)
            } else { Text(state.elapsedText) }
        }
        .monospacedDigit().lineLimit(1).multilineTextAlignment(alignment)
        .accessibilityLabel("shot time")
    }
}
