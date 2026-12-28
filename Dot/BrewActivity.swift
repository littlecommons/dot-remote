#if os(iOS)
import ActivityKit
import Foundation
import ScaleCore

/// Mirrors the connected scale in a Live Activity on the Lock Screen, Dynamic
/// Island and paired Apple Watch. The app stays connected in the background only
/// while this is showing, so a held scale is always visible to the user.
@MainActor
final class BrewActivity {
    static let enabledKey = "dot.backgroundConnection"

    /// Activities can only be started while the app is on screen.
    var canStart = false
    private let scale: ScaleController
    private var activity: Activity<BrewActivityAttributes>?
    private var startedForThisLink = false
    private var shown: BrewActivityAttributes.ContentState?
    private var lastUpdate: TimeInterval = 0

    var isEnabled: Bool { UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true }
    var isShowing: Bool {
        guard let activity else { return false }
        return activity.activityState == .active || activity.activityState == .stale
    }

    init(scale: ScaleController) {
        self.scale = scale
        // Remove anything left over from a launch that ended unexpectedly.
        for old in Activity<BrewActivityAttributes>.activities { Self.end(old) }
    }

    /// Called about four times a second while the app is running.
    func sync() {
        guard scale.isConnected, isEnabled else {
            if let activity { Self.end(activity) }
            activity = nil
            shown = nil
            if !scale.isConnected { startedForThisLink = false }
            if !canStart, scale.isConnected { scale.background() }
            return
        }
        if activity != nil, !isShowing {
            // Swiped away by the user, or ended by the system.
            activity = nil
            shown = nil
            if !canStart { scale.background(); return }
        }
        if activity == nil { start() } else { update() }
    }

    private func start() {
        // Wait for a first reading, and respect a dismissal until reconnecting.
        guard canStart, !startedForThisLink, scale.isFresh,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        startedForThisLink = true
        let state = currentState()
        activity = try? Activity.request(attributes: BrewActivityAttributes(), content: content(state))
        shown = state
        lastUpdate = scale.now
    }

    private func update() {
        let state = currentState()
        let age = scale.now - lastUpdate
        // Once a second when something changed, and a heartbeat before the
        // content is marked stale.
        guard let activity, (state != shown && age >= 1) || age >= 10 else { return }
        shown = state
        lastUpdate = scale.now
        let next = content(state)
        nonisolated(unsafe) let target = activity
        Task { await target.update(next) }
    }

    private func content(_ state: BrewActivityAttributes.ContentState) -> ActivityContent<BrewActivityAttributes.ContentState> {
        ActivityContent(state: state, staleDate: Date().addingTimeInterval(20))
    }

    private func currentState() -> BrewActivityAttributes.ContentState {
        let elapsed = scale.snapshot.elapsedSeconds(at: scale.now).map(Int.init)
        var startedAt: Date?
        if scale.snapshot.timerState == .running, let elapsed {
            let estimate = Date().addingTimeInterval(-Double(elapsed))
            // The scale reports whole seconds. Keep the first estimate unless the
            // clock really moved, or the display would jitter.
            if let old = shown?.startedAt, abs(old.timeIntervalSince(estimate)) < 1.5 { startedAt = old }
            else { startedAt = estimate }
        }
        let isOunces = scale.snapshot.unit == .ounces
        let places = isOunces ? 100.0 : 10.0
        return .init(weight: scale.displayedWeight.map { ($0 * places).rounded() / places },
                     isOunces: isOunces,
                     ratio: scale.currentRatio.map { ($0 * 100).rounded() / 100 },
                     // While running, the system counts from startedAt instead.
                     elapsed: startedAt == nil ? elapsed : nil,
                     startedAt: startedAt)
    }

    private static func end(_ activity: Activity<BrewActivityAttributes>) {
        nonisolated(unsafe) let target = activity
        Task { await target.end(nil, dismissalPolicy: .immediate) }
    }
}
#endif
