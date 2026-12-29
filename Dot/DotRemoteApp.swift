import SwiftUI
#if os(iOS)
import UIKit
import WidgetKit
#endif

@main
struct DotRemoteApp: App {
    @State private var scale: ScaleController
    @Environment(\.scenePhase) private var scenePhase
    /// Off when the app is opened from the Live Activity, to see the brew.
    @State private var showsIntro = true
    #if os(iOS)
    private let activity: BrewActivity
    @State private var handoff: ScaleHandoff
    #endif

    init() {
        let scale = ScaleController()
        if !ProcessInfo.processInfo.arguments.contains("--preview"), let saved = SavedRecipe.load() {
            _ = scale.configureRecipe(dose: saved.dose, target: saved.ratio)
        }
        _scale = State(initialValue: scale)
        #if os(iOS)
        // The numbers and graph switch has no font setting in SwiftUI. Its bar
        // has a fixed size, so past 17 points the words would be cut off.
        let small = UIFont.preferredFont(forTextStyle: .subheadline)
        if let serif = small.fontDescriptor.withDesign(.serif) {
            UISegmentedControl.appearance().setTitleTextAttributes([.font: UIFont(descriptor: serif, size: min(small.pointSize, 17))], for: .normal)
        }
        let activity = BrewActivity(scale: scale)
        scale.onUpdate = { activity.sync() }
        self.activity = activity
        // Created here so a message from the watch is answered even when it
        // launches the app without a window.
        _handoff = State(initialValue: ScaleHandoff(scale: scale))
        #endif
    }

    var body: some Scene {
        WindowGroup {
            screen
                .littleCommonsIntro(isEnabled: showsIntro)
                #if os(iOS)
                .onContinueUserActivity(NSUserActivityTypeLiveActivity) { _ in showsIntro = false }
                #endif
                .preferredColorScheme(previewAppearance)
                .tint(CalmTheme.accent)
                .task {
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("--preview") {
                        scale.loadPreview()
                        #if os(iOS)
                        // Native orientation captures use the real UIWindowScene,
                        // never an image rotation or a forced production layout.
                        try? await Task.sleep(for: .milliseconds(800))
                        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
                            let args = ProcessInfo.processInfo.arguments
                            let orientation: UIInterfaceOrientationMask = args.contains("--landscape") ? .landscapeLeft :
                                (args.contains("--landscape-right") ? .landscapeRight : .portrait)
                            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
                            scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientation))
                        }
                        #endif
                    }
                    #endif
                    #if os(iOS)
                    guard scenePhase != .background else { return }
                    #endif
                    scale.activate()
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    #if os(iOS)
                    handoff.isOnScreen = phase == .active
                    activity.canStart = phase == .active
                    #endif
                    if phase == .active {
                        scale.activate()
                        #if os(iOS)
                        handoff.requestScale()
                        #endif
                    } else if phase == .background { leaveScreen() }
                    updateIdleTimer()
                }
                .onChange(of: scale.isConnected) { _, _ in updateIdleTimer() }
        }
        #if os(macOS)
        .defaultSize(width: 390, height: 780)
        #endif
    }

    // Production inherits the device setting. Overrides exist only for
    // explicitly simulated development previews.
    private var previewAppearance: ColorScheme? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--preview") {
            if arguments.contains("--dark") { return .dark }
            if arguments.contains("--light") { return .light }
        }
        #endif
        return nil
    }

    @ViewBuilder private var screen: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--large-text") {
            contentView.environment(\.dynamicTypeSize, .accessibility3)
        } else {
            contentView
        }
        #else
        contentView
        #endif
    }

    private var contentView: some View {
        #if os(iOS)
        ContentView(scale: scale, inUseElsewhere: handoff.inUseElsewhere)
        #else
        ContentView(scale: scale)
        #endif
    }

    /// Stay connected only while the Live Activity shows it.
    private func leaveScreen() {
        #if os(iOS)
        if activity.isEnabled, activity.isShowing { scale.continueInBackground(); return }
        #endif
        scale.background()
    }

    private func updateIdleTimer() {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = scenePhase == .active && scale.isConnected
        #endif
    }
}
