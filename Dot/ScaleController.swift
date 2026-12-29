import CoreBluetooth
import Foundation
import Observation
import OSLog
import ScaleCore

struct NearbyScale: Identifiable {
    let id: UUID
    let name: String
    let signal: Int
    let brand: ScaleBrand
}

enum ConnectionPhase: Equatable {
    case disconnected, searching, connecting, identifying, connected, reconnecting
    case unavailable(String)
}

private enum TarePurpose { case ordinary, cup, dose }

@Observable @MainActor
final class ScaleController: NSObject {
    private(set) var phase: ConnectionPhase = .disconnected
    private(set) var snapshot = ScaleSnapshot()
    private(set) var nearby: [NearbyScale] = []
    private(set) var deviceName = "scale"
    private(set) var brand: ScaleBrand = .timemore
    private(set) var hasTimer = true
    private(set) var model = ""
    private(set) var firmware = ""
    private(set) var manufacturer = ""
    private(set) var message: String?
    private(set) var rejectedPackets = 0
    private(set) var busy = false
    private(set) var now = ProcessInfo.processInfo.systemUptime
    private(set) var isDemo = false
    private(set) var brew = BrewRatioSession()
    /// The curve of the latest brew. Kept in memory only.
    private(set) var recording = BrewRecording()
    private(set) var doseCapture = DoseCapture()
    private(set) var autoBrew = AutoBrew()
    private(set) var unitChangePending = false
    private(set) var autoSelected = false
    private(set) var vesselTare = VesselTare()
    private(set) var savedWeights: [SavedWeight] = {
        guard let data = UserDefaults.standard.data(forKey: "dot.savedWeights"),
              let weights = try? JSONDecoder().decode([SavedWeight].self, from: data) else { return [] }
        return weights
    }()
    var autoEnabled = UserDefaults.standard.bool(forKey: "dot.autoBrewEnabled") {
        didSet { UserDefaults.standard.set(autoEnabled, forKey: "dot.autoBrewEnabled"); disarmAuto() }
    }
    var autoMode = AutoBrewMode(rawValue: UserDefaults.standard.string(forKey: "dot.autoBrewMode") ?? "") ?? .espresso {
        didSet { UserDefaults.standard.set(autoMode.rawValue, forKey: "dot.autoBrewMode"); autoBrew.changeMode(autoMode) }
    }
    private let espressoQuietSeconds = 5.0

    /// Runs after each tick and whenever the link changes, including while the
    /// iPhone app is in the background and SwiftUI is not updating.
    @ObservationIgnored var onUpdate: (() -> Void)?
    @ObservationIgnored var onTargetReached: (() -> Void)?
    /// The watch loses its link often, so it continues a brew after reconnecting.
    @ObservationIgnored var resumesBrewAfterReconnect = false

    @ObservationIgnored private var manager: CBCentralManager?
    @ObservationIgnored private var peripheral: CBPeripheral?
    @ObservationIgnored private var knownPeripherals: [UUID: (device: CBPeripheral, brand: ScaleBrand, name: String)] = [:]
    /// Set for scales that never confirm a command. The queue, replies and
    /// settings below belong to Timemore scales, which do.
    @ObservationIgnored private var streaming: (any StreamingScale)?
    @ObservationIgnored private var link: ScaleLink?
    @ObservationIgnored private var awaitedTimer: (control: ScaleControl, state: ScaleTimerState, deadline: TimeInterval)?
    @ObservationIgnored private var lastHeard: TimeInterval?
    @ObservationIgnored private var estimatedFlow = FlowEstimator()
    @ObservationIgnored private var selectedID: UUID?
    @ObservationIgnored private var uplink: CBCharacteristic?
    @ObservationIgnored private var downlink: CBCharacteristic?
    @ObservationIgnored private var stream = PacketStream()
    @ObservationIgnored private var discoveredServices: Set<CBUUID> = []
    @ObservationIgnored private var remainingReads: Set<CBUUID> = []
    @ObservationIgnored private var queue: [ScaleRequest] = []
    @ObservationIgnored private var pending: (request: ScaleRequest, deadline: TimeInterval)?
    @ObservationIgnored private var readRecovery = StateReadRecovery()
    @ObservationIgnored private var queueWaitingSince: TimeInterval?
    @ObservationIgnored private var watchdog: Timer?
    @ObservationIgnored private var connectionDeadline: TimeInterval?
    @ObservationIgnored private var reconnectAt: TimeInterval?
    @ObservationIgnored private var retryDelay: TimeInterval = 1
    @ObservationIgnored private var foreground = true
    @ObservationIgnored private var wantsConnection = false
    @ObservationIgnored private var wantsDiscovery = false
    @ObservationIgnored private var demoSeconds = 0.0
    @ObservationIgnored private var demoTimer: ScaleTimerState = .reset
    /// Tenths of a gram.
    @ObservationIgnored private var demoWeight = 3199.0
    @ObservationIgnored private var lastDemoTick: TimeInterval = 0
    @ObservationIgnored private var tarePurpose: TarePurpose = .ordinary
    @ObservationIgnored private var demoDoseArmedAt: TimeInterval?
    @ObservationIgnored private var queuedAutoControl: ScaleControl?
    @ObservationIgnored private var expectedSetting: ScaleSetting?
    @ObservationIgnored private var released = false
    @ObservationIgnored private var backgroundIdle: BackgroundIdle?
    @ObservationIgnored private var targetAlert = TargetYieldAlert()
    @ObservationIgnored private var interruptedYield: Double?
    private static let deviceKey = "dot.lastPeripheral"
    private static let autoConnectKey = "dot.autoConnect"
    private static let brandKey = "dot.lastBrand"
    private static let checkedModels: Set<String> = ["TES017", "TES016"]
    private static let information = CBUUID(string: "180A")
    private static let modelNumber = CBUUID(string: "2A24")
    private static let firmwareRevision = CBUUID(string: "2A26")
    private static let manufacturerName = CBUUID(string: "2A29")
    private let logger = Logger(subsystem: "DotRemote", category: "Bluetooth")

    var isConnected: Bool { phase == .connected }
    var isFresh: Bool { isConnected && snapshot.isFresh(at: now) }
    private var linkCanControl: Bool { isFresh && snapshot.unit != nil && !unitChangePending && !busy && snapshot.isOverloaded == false }
    var canControl: Bool { linkCanControl && !doseCapture.phase.isActive }
    var canControlTimer: Bool { canControl && snapshot.timerState != nil }
    /// Some scales ignore start until a paused timer is reset.
    var canStartTimer: Bool {
        canControlTimer && (snapshot.timerState != .paused || streaming?.resumesPausedTimer ?? true)
    }
    var canCaptureDose: Bool { linkCanControl && snapshot.unit == .grams && snapshot.timerState != .running && !autoSelected && !doseCapture.phase.isActive }
    /// Only Timemore's protocol covers the scale's name and unit.
    var hasScaleSettings: Bool { brand == .timemore }
    var canEditScaleSettings: Bool { hasScaleSettings && linkCanControl && snapshot.timerState != nil && snapshot.timerState != .running && !autoBrew.phase.isActive && !doseCapture.phase.isActive }
    var canDisplayMeasurements: Bool { isConnected && !unitChangePending && !vesselTare.hardwareTarePending }
    var netGrams: Double? {
        guard !unitChangePending, let gross = snapshot.grams(at: now) else { return nil }
        return vesselTare.netGrams(gross: gross)
    }
    /// The scale's own figure, or one worked out from the weight.
    private var measuredFlow: Double?
    var displayedFlow: Double? { canDisplayMeasurements && isFresh ? measuredFlow : nil }
    var displayedWeight: Double? {
        guard canDisplayMeasurements else { return nil }
        return snapshot.unit == .grams ? netGrams : snapshot.displayedWeight(at: now)
    }
    var canUseSavedWeight: Bool {
        canControl && snapshot.unit == .grams && snapshot.timerState != nil && snapshot.timerState != .running
    }
    var canCaptureVesselWeight: Bool {
        canUseSavedWeight && !autoSelected && (snapshot.grams(at: now) ?? 0) > 0
    }
    var currentRatio: Double? {
        guard canDisplayMeasurements, netGrams != nil, let recipe = brew.recipe else { return nil }
        if [.stopping, .finished].contains(autoBrew.phase), let finalYield = autoBrew.finalYield {
            return finalYield / recipe.doseGrams
        }
        return brew.ratio(at: now)
    }
    var needsBluetoothSettings: Bool { !isDemo && CBManager.authorization == .denied }
    var status: String {
        switch phase {
        case .disconnected: "not connected"
        case .searching: "looking for your scale…"
        case .connecting: "connecting…"
        case .identifying: "checking scale…"
        case .reconnecting: "reconnecting…"
        case .unavailable(let reason): reason
        case .connected:
            if snapshot.isOverloaded == true { "scale overloaded" }
            else if snapshot.unit == .ounces { "scale is set to ounces" }
            else if snapshot.unit == nil || (hasTimer && snapshot.timerState == nil) { "waiting for scale settings…" }
            else if !isFresh { "waiting for fresh readings…" }
            else { "connected" }
        }
    }

    func activate() {
        foreground = true
        backgroundIdle = nil
        startWatchdog()
        if isDemo { return }
        if released {
            released = false
            wantsConnection = true
        }
        if !wantsConnection, manager == nil,
           UserDefaults.standard.bool(forKey: Self.autoConnectKey),
           let saved = UserDefaults.standard.string(forKey: Self.deviceKey), let id = UUID(uuidString: saved) {
            selectedID = id
            wantsConnection = true
        }
        if wantsConnection {
            ensureManager()
            if manager?.state == .poweredOn, peripheral == nil { scan() }
        }
    }

    func background() {
        foreground = false
        backgroundIdle = nil
        manager?.stopScan()
        clearLink()
        phase = .disconnected
        watchdog?.invalidate()
        watchdog = nil
        onUpdate?()
    }

    /// Keeps an existing link after the app leaves the screen. It never scans or
    /// reconnects from the background, and lets go of a scale nobody is using.
    func continueInBackground() {
        guard isConnected else { background(); return }
        foreground = false
        manager?.stopScan()
        backgroundIdle = BackgroundIdle(at: ProcessInfo.processInfo.systemUptime)
    }

    /// Frees the scale for the user's other device. Opening this app again
    /// reconnects, unlike an explicit disconnect.
    func release() {
        guard !isDemo else { return }
        released = wantsConnection
        wantsConnection = false
        wantsDiscovery = false
        reconnectAt = nil
        manager?.stopScan()
        clearLink()
        phase = .disconnected
        message = nil
        onUpdate?()
    }

    func startDiscovery() {
        guard !isDemo, !isConnected else { return }
        foreground = true
        released = false
        interruptedYield = nil
        wantsDiscovery = true
        wantsConnection = true
        selectedID = nil
        reconnectAt = nil
        message = nil
        nearby = []
        clearLink()
        startWatchdog()
        ensureManager()
        if manager?.state == .poweredOn { scan() }
    }

    func choose(_ id: UUID) {
        guard let next = knownPeripherals[id], !isDemo else { return }
        selectedID = id
        wantsDiscovery = false
        wantsConnection = true
        connect(next.device, as: next.brand, name: next.name)
    }

    func disconnect() {
        wantsConnection = false
        wantsDiscovery = false
        released = false
        reconnectAt = nil
        UserDefaults.standard.set(false, forKey: Self.autoConnectKey)
        manager?.stopScan()
        clearLink()
        interruptedYield = nil
        phase = .disconnected
        message = nil
        onUpdate?()
    }

    func perform(_ control: ScaleControl) {
        guard canControl, control == .tare || canControlTimer, control != .start || canStartTimer else { return }
        cancelUnsentAutoControl()
        if control == .tare { recording.clear() }
        switch control {
        case .start:
            if autoSelected, snapshot.unit == .grams, let grams = netGrams {
                autoBrew.manualStartRequested(mode: autoMode, quietSeconds: espressoQuietSeconds, grams: grams, at: now)
            } else { resetAutoDetector() }
        case .pause:
            autoBrew.suspend()
        case .reset:
            resetAutoDetector()
        case .tare:
            resetAutoDetector()
            interruptedYield = nil
            targetAlert.reset()
            vesselTare.beginHardwareTare()
            tarePurpose = .cup
            brew.beginCupTare()
        }
        enqueueControl(control)
    }

    func configureRecipe(dose: Double, target: Double) -> Bool {
        guard let recipe = try? BrewRecipe(doseGrams: dose, targetRatio: target) else { return false }
        brew.configure(recipe)
        if brew.preparation != .ready, !unitChangePending, let grams = netGrams, grams >= 0 {
            brew.adoptNetYield(grams: grams, at: now)
        }
        doseCapture.cancel()
        message = nil
        return true
    }

    private func cancelUnsentAutoControl() {
        guard let control = queuedAutoControl else { return }
        queue.removeAll { $0 == .control(control) }
        queuedAutoControl = nil
        busy = pending != nil || !queue.isEmpty
        if !busy { queueWaitingSince = nil }
    }

    private func resetAutoDetector() {
        autoBrew.disarm()
        cancelUnsentAutoControl()
    }

    private func disarmAuto() {
        autoSelected = false
        resetAutoDetector()
    }

    func selectAutoMode(_ mode: AutoBrewMode?) {
        guard let mode else { disarmAuto(); return }
        autoMode = mode
        if !autoSelected { toggleAutoBrew() }
    }

    func toggleAutoBrew() {
        if autoSelected { disarmAuto(); return }
        guard autoEnabled, canControlTimer, snapshot.unit == .grams, let grams = netGrams else { return }
        autoSelected = true
        message = nil
        if snapshot.timerState == .running {
            autoBrew.watchRunningTimer(mode: autoMode, quietSeconds: espressoQuietSeconds, grams: grams, at: now)
        } else { prepareSelectedAuto() }
    }

    private func prepareSelectedAuto() {
        guard autoSelected, autoEnabled, canControlTimer, snapshot.unit == .grams,
              [.idle, .finished].contains(autoBrew.phase),
              brew.preparation == .ready, brew.baselineIsTared, let grams = netGrams,
              snapshot.timerState == .reset, snapshot.elapsedSeconds(at: now) == 0 else { return }
        _ = autoBrew.arm(mode: autoMode, quietSeconds: espressoQuietSeconds, grams: grams, timer: .reset, at: now)
    }

    @discardableResult func saveWeight(id: UUID? = nil, name: String, grams: Double) -> Bool {
        guard let weight = try? SavedWeight(id: id ?? UUID(), name: name, grams: grams) else { return false }
        if let index = savedWeights.firstIndex(where: { $0.id == weight.id }) { savedWeights[index] = weight }
        else { savedWeights.append(weight) }
        persistSavedWeights()
        return true
    }

    func deleteWeight(_ id: UUID) {
        savedWeights.removeAll { $0.id == id }
        persistSavedWeights()
    }

    private func persistSavedWeights() {
        if let data = try? JSONEncoder().encode(savedWeights) { UserDefaults.standard.set(data, forKey: "dot.savedWeights") }
    }

    @discardableResult func applySavedWeight(_ weight: SavedWeight) -> Bool {
        guard canUseSavedWeight, let gross = snapshot.grams(at: now), gross >= -0.2 else { return false }
        resetAutoDetector()
        vesselTare.apply(weight)
        targetAlert.reset()
        recording.clear()
        brew.beginSavedWeightBaseline()
        message = nil
        updateBrewMeasurements()
        return true
    }

    func clearSavedTare() {
        guard canUseSavedWeight else { return }
        resetAutoDetector()
        vesselTare.clear()
        recording.clear()
        brew.invalidate()
        message = nil
    }

    func changeUnit(_ unit: WeightUnit) { writeSetting(.unit(unit)) }

    func changeName(_ name: String) {
        guard let valid = try? ScaleDeviceName(name) else { message = "use 1–16 utf-8 bytes without control characters."; return }
        writeSetting(.name(valid))
    }

    private func writeSetting(_ setting: ScaleSetting) {
        guard canEditScaleSettings else { return }
        disarmAuto()
        message = nil
        if case .unit = setting {
            brew.invalidate()
            vesselTare.clear()
            unitChangePending = true
            snapshot.invalidateMeasurements()
        }
        if isDemo {
            switch setting {
            case .unit(let unit): snapshot.apply(.unit(unit), at: now, integrity: .unavailable)
            case .name(let name): deviceName = name.value
            }
            unitChangePending = false
            updateDemo()
            return
        }
        queue = [.setting(setting)]
        expectedSetting = setting
        busy = true
        queueWaitingSince = now
        drainQueue()
    }

    func clearRecipe() {
        brew = BrewRatioSession()
        cancelDoseCapture()
    }

    func beginAutomaticDose() {
        guard canCaptureDose else { return }
        brew.invalidate()
        vesselTare.beginHardwareTare()
        doseCapture.begin(at: now)
        tarePurpose = .dose
        demoDoseArmedAt = isDemo ? now : nil
        enqueueControl(.tare)
    }

    func cancelDoseCapture() {
        doseCapture.cancel()
        demoDoseArmedAt = nil
    }

    private func finishTare(succeeded: Bool, outcomeKnown: Bool = true) {
        vesselTare.finishHardwareTare(succeeded: succeeded, outcomeKnown: outcomeKnown)
        switch tarePurpose {
        case .cup: brew.acknowledgeCupTare(succeeded: succeeded)
        case .dose: doseCapture.acknowledgeTare(succeeded: succeeded)
        case .ordinary: break
        }
        tarePurpose = .ordinary
    }

    private func enqueueControl(_ control: ScaleControl, automatic: Bool = false) {
        if isDemo {
            switch control {
            case .tare: demoWeight = 0
            case .start: demoTimer = .running
            case .pause: demoTimer = .paused
            case .reset: demoTimer = .reset; demoSeconds = 0
            }
            if control == .tare { finishTare(succeeded: true) }
            autoBrew.commandAcknowledged(control, succeeded: true)
            autoBrew.timerReported(demoTimer, isReadback: true)
            updateDemo()
            return
        }
        message = nil
        if streaming != nil { send(control); return }
        queuedAutoControl = automatic ? control : nil
        queue = [.control(control)]
        queueWaitingSince = now
        busy = true
        drainQueue()
    }

    func clearMessage() { message = nil }

    /// Sends a command to a scale that will not confirm it. A tare shows as a
    /// settled zero, and a timer command as the timer changing.
    private func send(_ control: ScaleControl) {
        guard canWrite, let data = streaming?.data(for: control) else {
            if control == .tare { finishTare(succeeded: false) } else { disarmAuto() }
            message = "bluetooth is busy. try the control again."
            return
        }
        write(data)
        if control == .tare { finishTare(succeeded: true); return }
        let state: ScaleTimerState = switch control {
        case .pause: .paused
        case .reset: .reset
        default: .running
        }
        awaitedTimer = (control, state, now + 3)
        busy = true
        autoBrew.commandAcknowledged(control, succeeded: true)
    }

    private var canWrite: Bool {
        guard isConnected, let peripheral, let downlink else { return false }
        return !downlink.properties.contains(.writeWithoutResponse) || peripheral.canSendWriteWithoutResponse
    }

    private func write(_ data: Data) {
        guard let peripheral, let downlink else { return }
        peripheral.writeValue(data, for: downlink,
                              type: downlink.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse)
    }

    func refreshState() {
        guard streaming == nil, isConnected, !busy, !autoBrew.phase.isActive else { return }
        readRecovery = StateReadRecovery()
        queue = [.read(.unit), .read(.battery), .read(.timer), .read(.name)]
        queueWaitingSince = ProcessInfo.processInfo.systemUptime
        busy = true
        message = nil
        drainQueue()
    }

    #if DEBUG
    func loadPreview() {
        now = ProcessInfo.processInfo.systemUptime
        isDemo = true
        phase = .connected
        deviceName = "TIMEMORE_Dot"
        model = "TES017"
        firmware = "v1.0.4"
        manufacturer = "TIMEMORE"
        snapshot.apply(.unit(.grams), at: now, integrity: .unavailable)
        snapshot.apply(.battery(percent: 100, bars: 3), at: now, integrity: .unavailable)
        let isLong = ProcessInfo.processInfo.arguments.contains("--long")
        demoSeconds = isLong ? 210 : 28
        demoTimer = ProcessInfo.processInfo.arguments.contains("--running") ? .running : .paused
        demoWeight = isLong ? 3124 : ProcessInfo.processInfo.arguments.contains("--low") ? 236 : 365
        lastDemoTick = now
        if ProcessInfo.processInfo.arguments.contains("--auto") {
            autoEnabled = true
            autoMode = ProcessInfo.processInfo.arguments.contains("--pourover") ? .pourOver : .espresso
        }
        if ProcessInfo.processInfo.arguments.contains("--ratio") {
            _ = configureRecipe(dose: 18, target: ProcessInfo.processInfo.arguments.contains("--low") ? 2.5 : 2)
            brew.beginCupTare()
            brew.acknowledgeCupTare(succeeded: true)
            brew.observe(grams: 0, at: now - 0.4)
            brew.observe(grams: 0, at: now - 0.2)
            brew.observe(grams: 0, at: now - 0.1)
        }
        if ProcessInfo.processInfo.arguments.contains("--shot") {
            // First drops at six seconds, then a flow that slowly settles.
            func poured(_ t: Double) -> Double { t < 6 ? 0 : (t - 6) - 3 * (1 - exp(-(t - 6) / 3)) }
            for step in 0..<Int(demoSeconds * 10) {
                let t = Double(step) / 10
                recording.observe(grams: demoWeight / 10 * poured(t) / poured(demoSeconds), timer: .running,
                                  elapsed: t.rounded(.down), at: now - demoSeconds + t)
            }
        }
        if ProcessInfo.processInfo.arguments.contains("--pressed") {
            // The scale pressed by hand, then left empty with the timer running.
            func pressed(_ t: Double) -> Double {
                switch t {
                case 1.5..<2.4: 44 * sin((t - 1.5) / 0.9 * .pi)
                case 3.7..<5.2: 62 * sin((t - 3.7) / 1.5 * .pi)
                case 7.2..<8: 53 * sin((t - 7.2) / 0.8 * .pi)
                case 9..<14.4: 10 + (t - 9) * 7 + 2 * sin(t * 9)
                case 14.4..<15.6: 26
                case 15.6..<16.4: 30 + (t - 15.6) * 40
                default: 0
                }
            }
            let untimed = ProcessInfo.processInfo.arguments.contains("--untimed")
            demoTimer = untimed ? .reset : .running
            demoWeight = 0
            for step in 0..<Int(demoSeconds * 10) {
                let t = Double(step) / 10, slow = untimed && t < 2 ? t * 4 : pressed(t)
                recording.observe(grams: slow, timer: demoTimer, elapsed: untimed ? 0 : t.rounded(.down), at: now - demoSeconds + t)
            }
            if untimed { demoSeconds = 0 }
        }
        if ProcessInfo.processInfo.arguments.contains("--auto-on") { autoSelected = true }
        if ProcessInfo.processInfo.arguments.contains("--weights") {
            savedWeights = [try! SavedWeight(name: "espresso cup", grams: 92.4), try! SavedWeight(name: "pour-over server", grams: 319.9)]
        }
        updateDemo()
        startWatchdog()
    }
    #endif

    private func updateDemo() {
        snapshot.apply(.timer(demoTimer), at: now, integrity: .unavailable)
        // Decode real packet framing even in the clearly labeled UI preview.
        let weight = UInt32(bitPattern: Int32(demoWeight))
        let seconds = UInt16(demoSeconds)
        var bytes: [UInt8] = [0xA5, 0x5A, 1, 1, 0, 9]
        bytes += [UInt8(truncatingIfNeeded: weight >> 24), UInt8(truncatingIfNeeded: weight >> 16),
                  UInt8(truncatingIfNeeded: weight >> 8), UInt8(truncatingIfNeeded: weight)]
        bytes += [0, demoTimer == .running ? 21 : 0,
                  UInt8(seconds >> 8), UInt8(truncatingIfNeeded: seconds), 0, 0, 0]
        if let frame = try? ScaleProtocol.parse(bytes, allowZeroCRC: true), let event = try? ScaleProtocol.decode(frame) {
            snapshot.apply(event, at: now, integrity: frame.integrity)
            updateBrewMeasurements()
        }
    }

    private func ensureManager() {
        if manager == nil {
            // All delegate calls are delivered on the main queue. The explicit
            // @preconcurrency conformances below assert that actor contract.
            manager = CBCentralManager(delegate: self, queue: .main)
        }
    }

    private func startWatchdog() {
        guard watchdog == nil else { return }
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        now = ProcessInfo.processInfo.systemUptime
        defer { onUpdate?() }
        if backgroundIdle != nil {
            backgroundIdle?.observe(weight: snapshot.displayedWeight(at: now), timer: snapshot.timerState, at: now)
            if backgroundIdle?.hasExpired(at: now) == true { background(); return }
        }
        if isDemo {
            if let armed = demoDoseArmedAt, now - armed >= 2, doseCapture.phase.isActive {
                demoWeight = 180
            }
            if demoTimer == .running {
                demoSeconds = min(demoSeconds + now - lastDemoTick, 3599)
                if !ProcessInfo.processInfo.arguments.contains("--pressed") { demoWeight += 21 * (now - lastDemoTick) }
            }
            lastDemoTick = now
            updateDemo()
            doseCapture.checkTimeout(at: now)
            autoBrew.checkFreshness(at: now)
            prepareSelectedAuto()
            return
        }
        doseCapture.checkTimeout(at: now)
        let detectorWasActive = autoBrew.phase.isActive
        autoBrew.checkFreshness(at: now)
        if detectorWasActive, autoBrew.phase == .idle { disarmAuto() }
        prepareSelectedAuto()
        if !autoBrew.phase.isActive { cancelUnsentAutoControl() }
        if streaming != nil, isConnected { keepStreaming() }
        if let deadline = connectionDeadline, now >= deadline {
            fail("connection timed out. wake the scale and try again.", retry: true)
            return
        }
        if let next = reconnectAt, now >= next, foreground, wantsConnection {
            reconnectAt = nil
            scan()
        }
        if let sent = pending, now >= sent.deadline {
            if case .control(let action) = sent.request {
                if action == .tare { finishTare(succeeded: false, outcomeKnown: false) }
                disarmAuto()
                message = "no reply for \(action.rawValue). the result is unknown; the command was not retried."
            } else if case .setting(let setting) = sent.request {
                message = "no reply for the setting change. checking the scale; the write was not retried."
                queue.append(.read(setting.query))
            } else if let retry = readRecovery.retry(after: sent.request) {
                queue.append(retry)
            } else {
                if case .read(let query) = sent.request, query == expectedSetting?.query { expectedSetting = nil }
                if case .read(.timer) = sent.request, autoBrew.phase.isActive {
                    autoBrew.confirmationFailed("could not verify the auto timer state. use the timer manually.")
                }
                message = "couldn't read the scale settings. open scale and tap refresh state to try again."
                logger.notice("A state query exhausted its read-only retry budget")
            }
            pending = nil
            drainQueue()
        }
        if pending == nil, !queue.isEmpty, let started = queueWaitingSince, now - started >= 4 {
            queue = []
            queueWaitingSince = nil
            busy = false
            if tarePurpose != .ordinary { finishTare(succeeded: false) }
            disarmAuto()
            expectedSetting = nil
            message = "bluetooth is busy. try the control again."
        }
    }

    private func keepStreaming() {
        if canWrite, let due = streaming?.upkeep(at: now) { due.forEach(write) }
        if let awaited = awaitedTimer, now >= awaited.deadline {
            awaitedTimer = nil
            busy = false
            if autoSelected { disarmAuto() }
            message = "the scale's timer did not \(awaited.control.rawValue). check that the scale is in a timer mode."
        }
        if let lastHeard, now - lastHeard >= 5 {
            fail("the scale stopped sending readings. waiting for it.", retry: true)
        }
    }

    private func scan() {
        guard foreground, wantsConnection, manager?.state == .poweredOn else { return }
        guard peripheral == nil else { return }
        phase = selectedID == nil ? .searching : .reconnecting
        // Not every scale advertises its service, so names are checked too.
        manager?.scanForPeripherals(withServices: nil, options: nil)
    }

    private func connect(_ next: CBPeripheral, as nextBrand: ScaleBrand, name: String) {
        manager?.stopScan()
        clearLink()
        peripheral = next
        next.delegate = self
        phase = .connecting
        message = nil
        deviceName = name
        brand = nextBrand
        streaming = nextBrand.streamingScale(name: name)
        hasTimer = streaming?.hasTimer ?? true
        connectionDeadline = ProcessInfo.processInfo.systemUptime + 15
        manager?.connect(next, options: nil)
    }

    private func clearLink() {
        // A saved cup weight is an app offset that ends with the link, so only a
        // brew tared on the scale itself can continue afterwards.
        if resumesBrewAfterReconnect, vesselTare.applied == nil, brew.preparation == .ready {
            interruptedYield = brew.latestYieldGrams
        }
        let old = peripheral
        peripheral = nil
        old?.delegate = nil
        if let old, old.state != .disconnected { manager?.cancelPeripheralConnection(old) }
        uplink = nil
        downlink = nil
        pending = nil
        queue = [] // Never retain or replay a control after disconnection.
        readRecovery = StateReadRecovery()
        busy = false
        queueWaitingSince = nil
        connectionDeadline = nil
        discoveredServices = []
        remainingReads = []
        stream = PacketStream()
        streaming = nil
        link = nil
        awaitedTimer = nil
        lastHeard = nil
        estimatedFlow.reset()
        measuredFlow = nil
        recording.interrupt()
        rejectedPackets = 0
        snapshot = ScaleSnapshot()
        unitChangePending = false
        vesselTare.clear()
        expectedSetting = nil
        disarmAuto()
        brew.invalidate()
        if doseCapture.phase.isActive { doseCapture.fail("connection lost. reconnect and start again.") }
        tarePurpose = .ordinary
        model = ""
        firmware = ""
        manufacturer = ""
    }

    private func fail(_ reason: String, retry: Bool) {
        logger.notice("BLE link ended: \(reason, privacy: .public)")
        clearLink()
        message = reason
        defer { onUpdate?() }
        if retry, !foreground {
            // Nothing wakes the app now. Opening it again reconnects.
            backgroundIdle = nil
            phase = .disconnected
            return
        }
        if retry, foreground, wantsConnection, selectedID != nil {
            phase = .reconnecting
            reconnectAt = ProcessInfo.processInfo.systemUptime + retryDelay
            retryDelay = min(retryDelay * 2, 15)
        } else {
            wantsConnection = false
            phase = .unavailable(reason)
        }
    }

    private func completeIdentification() {
        guard let link, discoveredServices.contains(CBUUID(string: link.service)),
              remainingReads.isEmpty, let peripheral, let uplink, downlink != nil else { return }
        guard brand == .timemore else {
            guard phase == .identifying else { return }
            peripheral.setNotifyValue(true, for: uplink)
            return
        }
        guard discoveredServices.contains(Self.information) else { return }
        guard Self.checkedModels.contains(model) else {
            fail("this timemore scale is not supported yet.", retry: false)
            return
        }
        // Zero-CRC compatibility is backed by the physical v1.0.4 recording.
        // Other firmware keeps strict validation until separately verified.
        stream = PacketStream(allowZeroCRC: model == "TES017" && firmware == "v1.0.4")
        peripheral.setNotifyValue(true, for: uplink)
    }

    private func drainQueue() {
        guard pending == nil else { return }
        if let control = queuedAutoControl, !autoBrew.authorizesQueuedControl(control) { cancelUnsentAutoControl() }
        guard !queue.isEmpty else { busy = false; queueWaitingSince = nil; return }
        guard isConnected, let peripheral, let downlink else {
            queue = []; busy = false; queueWaitingSince = nil
            return
        }
        guard peripheral.canSendWriteWithoutResponse else { return }
        let request = queue.removeFirst()
        if let control = queuedAutoControl, request == .control(control) { queuedAutoControl = nil }
        // Install the correlation before transmitting; the reply can arrive immediately.
        pending = (request, ProcessInfo.processInfo.systemUptime + 3)
        busy = true
        queueWaitingSince = ProcessInfo.processInfo.systemUptime
        peripheral.writeValue(request.data, for: downlink, type: .withoutResponse)
    }

    private func receiveStreaming(_ data: Data) {
        guard let events = streaming?.receive(data, at: now) else { return }
        if !events.isEmpty { lastHeard = now }
        for event in events {
            if case .unit(let next) = event, let unit = snapshot.unit, unit != next {
                brew.invalidate()
                vesselTare.clear()
                disarmAuto()
                recording.clear()
                if doseCapture.phase.isActive { doseCapture.fail("units changed. set the scale to grams and start again.") }
            }
            snapshot.apply(event, at: now, integrity: .verified)
            if case .timer(let state) = event {
                let isReadback = awaitedTimer?.state == state
                autoBrew.timerReported(state, isReadback: isReadback)
                if isReadback {
                    awaitedTimer = nil
                    busy = false
                    message = nil
                }
            }
            if case .reading = event { updateBrewMeasurements() }
        }
        rejectedPackets = streaming?.rejectedPackets ?? 0
        prepareSelectedAuto()
    }

    private func receive(_ data: Data) {
        now = ProcessInfo.processInfo.systemUptime
        if streaming != nil { receiveStreaming(data); return }
        for frame in stream.receive(data) {
            do {
                let event = try ScaleProtocol.decode(frame)
                if case .unit(let next) = event, snapshot.unit != next {
                    brew.invalidate()
                    vesselTare.clear()
                    disarmAuto()
                    recording.clear()
                    if doseCapture.phase.isActive { doseCapture.fail("units changed. set the scale to grams and start again.") }
                }
                snapshot.apply(event, at: now, integrity: frame.integrity)
                if case .deviceName(let name) = event { deviceName = name }
                if case .timer(let state) = event {
                    let isReadback = pending.map { $0.request == .read(.timer) && $0.request.matches(frame) } ?? false
                    autoBrew.timerReported(state, isReadback: isReadback)
                    if !autoBrew.phase.isActive { cancelUnsentAutoControl() }
                    if let problem = autoBrew.problem { message = problem }
                }
                if case .measurement = event { updateBrewMeasurements() }
                if let sent = pending, sent.request.matches(frame) {
                    pending = nil
                    if case .read(.unit) = sent.request { unitChangePending = false }
                    if case .read(let query) = sent.request, let expected = expectedSetting, query == expected.query {
                        message = expected.matches(event) ? nil : "the scale did not keep the requested setting. try again."
                        expectedSetting = nil
                    }
                    if case .acknowledgement(_, let succeeded) = event, case .setting(let setting) = sent.request {
                        message = succeeded ? nil : "the scale could not save that setting."
                        readRecovery.reset(setting.query)
                        queue.append(.read(setting.query))
                    }
                    if case .acknowledgement(_, let succeeded) = event,
                       case .control(let action) = sent.request {
                        if action == .tare { finishTare(succeeded: succeeded) }
                        autoBrew.commandAcknowledged(action, succeeded: succeeded)
                        message = succeeded ? nil : "the scale could not complete \(action.rawValue)."
                        if succeeded, action != .tare {
                            readRecovery.reset(.timer)
                            queue.append(.read(.timer))
                        }
                    }
                    drainQueue()
                }
                prepareSelectedAuto()
            } catch {
                logger.error("Rejected a malformed scale payload")
                rejectedPackets += 1
            }
        }
        rejectedPackets = max(rejectedPackets, stream.rejectedPackets)
    }

    private func updateFlow() {
        if let reported = snapshot.displayedFlow(at: now) { measuredFlow = reported }
        else if let weight = snapshot.displayedWeight(at: now) { measuredFlow = estimatedFlow.observe(grams: weight, at: now) }
        else { measuredFlow = nil }
    }

    private func updateBrewMeasurements() {
        updateFlow()
        if vesselTare.hardwareTarePending { return }
        guard !unitChangePending, let grams = netGrams, let flow = measuredFlow else {
            if doseCapture.phase.isActive { doseCapture.fail("a valid gram reading is needed. start again.") }
            brew.invalidate()
            disarmAuto()
            return
        }
        // Dry coffee being weighed is not a brew.
        if !doseCapture.phase.isActive {
            recording.observe(grams: grams, timer: snapshot.timerState,
                              elapsed: snapshot.elapsedSeconds(at: now).map(Double.init), at: now)
        }
        if autoSelected, let action = autoBrew.observe(grams: grams, at: now) {
            if canControlTimer { enqueueControl(action, automatic: true) }
            else { disarmAuto(); message = "auto timer interrupted. use the timer controls manually." }
        }
        if !autoBrew.phase.isActive { cancelUnsentAutoControl() }
        let tracked = brew.preparation == .ready ? brew.latestYieldGrams : nil
        let pause = now - (brew.latestTime ?? now)
        brew.observe(grams: grams, at: now)
        if resumesBrewAfterReconnect, vesselTare.applied == nil, let tracked, pause > 2,
           brew.preparation == .needsTare { interruptedYield = tracked }
        if let previous = interruptedYield, let timer = snapshot.timerState {
            // A timer that was reset meanwhile means a new brew.
            if timer != .reset { _ = brew.resume(previousYield: previous, grams: grams, at: now) }
            interruptedYield = nil
        }
        if let recipe = brew.recipe, let yield = brew.freshYield(at: now),
           targetAlert.observe(yield: yield, target: recipe.targetYieldGrams, at: now) { onTargetReached?() }
        doseCapture.observe(grams: grams, flow: flow, at: now)
        prepareSelectedAuto()
    }
}

extension ScaleController: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: if wantsConnection, foreground { scan() }
        case .poweredOff:
            clearLink()
            phase = .unavailable("turn on bluetooth to connect.")
        case .unauthorized:
            clearLink()
            phase = .unavailable("allow bluetooth access in settings.")
        case .unsupported:
            clearLink()
            phase = .unavailable("bluetooth le is unavailable on this device.")
        case .resetting, .unknown: clearLink(); phase = .connecting
        @unknown default: clearLink(); phase = .unavailable("bluetooth is unavailable.")
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover found: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard foreground, wantsConnection, peripheral == nil else { return }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? found.name
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []).map(\.uuidString)
        let recognized = ScaleBrand.recognize(name: name, services: services)
        if let selectedID {
            guard found.identifier == selectedID else { return }
            let saved = UserDefaults.standard.string(forKey: Self.brandKey).flatMap(ScaleBrand.init)
            connect(found, as: recognized ?? knownPeripherals[selectedID]?.brand ?? saved ?? .timemore, name: name ?? "scale")
            return
        }
        guard let recognized else { return }
        knownPeripherals[found.identifier] = (found, recognized, name ?? "scale")
        guard wantsDiscovery else { return }
        let item = NearbyScale(id: found.identifier,
                               name: name ?? "nearby scale", signal: RSSI.intValue, brand: recognized)
        nearby.removeAll { $0.id == item.id }
        nearby.append(item)
        nearby.sort { $0.signal > $1.signal }
    }

    func centralManager(_ central: CBCentralManager, didConnect connected: CBPeripheral) {
        guard peripheral === connected else { return }
        phase = .identifying
        connectionDeadline = ProcessInfo.processInfo.systemUptime + 15
        connected.discoverServices(brand.links.map { CBUUID(string: $0.service) } + [Self.information])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect failed: CBPeripheral, error: (any Error)?) {
        guard peripheral === failed else { return }
        fail("could not connect. close other scale apps and wake your scale.", retry: true)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral disconnected: CBPeripheral,
                        error: (any Error)?) {
        guard peripheral === disconnected else { return }
        fail("connection lost. waiting for your scale.", retry: true)
    }
}

extension ScaleController: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ device: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard peripheral === device else { return }
        guard error == nil, let services = device.services,
              let offered = brand.links.first(where: { link in services.contains { $0.uuid == CBUUID(string: link.service) } }),
              brand != .timemore || services.contains(where: { $0.uuid == Self.information }) else {
            fail("the scale's required bluetooth services are missing.", retry: false)
            return
        }
        link = offered
        for service in services {
            if service.uuid == CBUUID(string: offered.service) {
                device.discoverCharacteristics([CBUUID(string: offered.readings), CBUUID(string: offered.commands)], for: service)
            } else if service.uuid == Self.information {
                device.discoverCharacteristics([Self.modelNumber, Self.firmwareRevision, Self.manufacturerName], for: service)
            }
        }
    }

    func peripheral(_ device: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        guard peripheral === device, let link else { return }
        guard error == nil, let characteristics = service.characteristics else {
            fail("could not discover the scale's bluetooth characteristics.", retry: true)
            return
        }
        discoveredServices.insert(service.uuid)
        if service.uuid == CBUUID(string: link.service) {
            uplink = characteristics.first { $0.uuid == CBUUID(string: link.readings) && !$0.properties.isDisjoint(with: [.notify, .indicate]) }
            downlink = characteristics.first {
                $0.uuid == CBUUID(string: link.commands) && !$0.properties.isDisjoint(with: brand == .timemore ? .writeWithoutResponse : [.writeWithoutResponse, .write])
            }
            guard uplink != nil, downlink != nil else {
                fail("this scale is missing the expected data or control channel.", retry: false)
                return
            }
        } else {
            guard brand != .timemore || characteristics.contains(where: { $0.uuid == Self.modelNumber && $0.properties.contains(.read) }) else {
                fail("the scale could not be identified safely.", retry: false)
                return
            }
            for characteristic in characteristics where characteristic.properties.contains(.read) {
                remainingReads.insert(characteristic.uuid)
                device.readValue(for: characteristic)
            }
        }
        completeIdentification()
    }

    func peripheral(_ device: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard peripheral === device else { return }
        if characteristic.uuid == uplink?.uuid {
            if error == nil, let data = characteristic.value { receive(data) }
            return
        }
        guard remainingReads.contains(characteristic.uuid) else { return }
        guard error == nil, let data = characteristic.value, let text = String(data: data, encoding: .utf8) else {
            if brand != .timemore {
                // Only shown as details, so a scale without them still works.
                remainingReads.remove(characteristic.uuid)
                completeIdentification()
                return
            }
            fail("could not read the scale identity.", retry: false)
            return
        }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        switch characteristic.uuid {
        case Self.modelNumber: model = value
        case Self.firmwareRevision: firmware = value
        case Self.manufacturerName: manufacturer = value
        default: break
        }
        remainingReads.remove(characteristic.uuid)
        completeIdentification()
    }

    func peripheral(_ device: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: (any Error)?) {
        guard peripheral === device, characteristic.uuid == uplink?.uuid else { return }
        guard error == nil, characteristic.isNotifying else {
            fail("could not subscribe to scale readings.", retry: true)
            return
        }
        connectionDeadline = nil
        reconnectAt = nil
        retryDelay = 1
        phase = .connected
        selectedID = device.identifier
        UserDefaults.standard.set(device.identifier.uuidString, forKey: Self.deviceKey)
        UserDefaults.standard.set(brand.rawValue, forKey: Self.brandKey)
        UserDefaults.standard.set(true, forKey: Self.autoConnectKey)
        now = ProcessInfo.processInfo.systemUptime
        lastHeard = now
        if streaming != nil { keepStreaming() } else { refreshState() }
    }

    func peripheralIsReady(toSendWriteWithoutResponse device: CBPeripheral) {
        guard peripheral === device else { return }
        drainQueue()
    }
}
