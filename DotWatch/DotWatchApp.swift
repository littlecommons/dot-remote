import SwiftUI
import WatchKit

@main
struct DotWatchApp: App {
    @State private var scale: ScaleController
    @State private var handoff: ScaleHandoff
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let scale = ScaleController()
        scale.resumesBrewAfterReconnect = true
        scale.onTargetReached = { WKInterfaceDevice.current().play(.notification) }
        if let saved = SavedRecipe.load() { _ = scale.configureRecipe(dose: saved.dose, target: saved.ratio) }
        _scale = State(initialValue: scale)
        _handoff = State(initialValue: ScaleHandoff(scale: scale))
    }

    var body: some Scene {
        WindowGroup {
            WatchBrewScreen(scale: scale, handoff: handoff)
                // Fills the round buttons in the corners, so it has to be dark.
                .tint(CalmPalette.surface)
                .fontDesign(.serif)
                #if DEBUG
                .task {
                    if ProcessInfo.processInfo.arguments.contains("--preview") { scale.loadPreview() }
                }
                #endif
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            handoff.isOnScreen = phase == .active
            switch phase {
            case .active:
                scale.activate()
                handoff.requestScale()
            case .background: scale.background()
            // With the wrist down the app stays in front for a while and keeps
            // its connection, so the target tap can still arrive.
            default: break
            }
        }
    }
}
