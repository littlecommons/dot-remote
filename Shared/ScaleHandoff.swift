#if canImport(WatchConnectivity)
import Observation
import WatchConnectivity

/// The scale accepts one connection, so the iPhone and watch apps pass it over.
/// A device on screen asks for the scale; the other lets go unless it is on
/// screen too. Both apps still work on their own when the other is out of reach.
@Observable @MainActor
final class ScaleHandoff: NSObject {
    private(set) var inUseElsewhere = false
    @ObservationIgnored var isOnScreen = false
    @ObservationIgnored private let scale: ScaleController
    @ObservationIgnored private var wantsScale = false
    nonisolated private static let request = "releaseScale"
    nonisolated private static let inUse = "inUse"

    init(scale: ScaleController) {
        self.scale = scale
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func requestScale() {
        inUseElsewhere = false
        guard WCSession.isSupported(), !scale.isConnected else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { wantsScale = true; return }
        wantsScale = false
        session.sendMessage([Self.request: true], replyHandler: { @Sendable reply in
            let inUse = reply[Self.inUse] as? Bool ?? false
            Task { @MainActor in self.inUseElsewhere = inUse && !self.scale.isConnected }
        }, errorHandler: { @Sendable _ in }) // Out of reach: carry on alone.
    }

    fileprivate func sessionChanged() {
        if wantsScale, isOnScreen { requestScale() }
    }

    /// Returns whether this device is keeping the scale.
    fileprivate func otherDeviceAsked() -> Bool {
        guard scale.isConnected else { return false }
        if isOnScreen { return true }
        scale.release()
        return false
    }
}

extension ScaleHandoff: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor in self.sessionChanged() }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.sessionChanged() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        nonisolated(unsafe) let reply = replyHandler
        guard message[Self.request] as? Bool == true else { reply([:]); return }
        Task { @MainActor in reply([Self.inUse: self.otherDeviceAsked()]) }
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { WCSession.default.activate() }
    #endif
}
#endif
