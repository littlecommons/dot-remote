import SwiftUI
#if os(iOS)
import UIKit
#endif

@main
struct DotRemoteApp: App {
    @State private var scale = ScaleController()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            screen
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
                    scale.activate()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { scale.activate() }
                    else if phase == .background { scale.background() }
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
            ContentView(scale: scale).environment(\.dynamicTypeSize, .accessibility3)
        } else {
            ContentView(scale: scale)
        }
        #else
        ContentView(scale: scale)
        #endif
    }

    private func updateIdleTimer() {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = scenePhase == .active && scale.isConnected
        #endif
    }
}
