import ScaleCore
import SwiftUI

struct WatchScaleScreen: View {
    let scale: ScaleController
    let handoff: ScaleHandoff

    private var isBusyConnecting: Bool { scale.phase == .connecting || scale.phase == .identifying }

    var body: some View {
        List {
            if scale.isConnected {
                Section {
                    Text(scale.deviceName)
                    if let percent = scale.snapshot.batteryPercent { LabeledContent("battery", value: "\(percent)%") }
                    if scale.snapshot.unit == .ounces, scale.hasScaleSettings {
                        Button("switch to grams") { scale.changeUnit(.grams) }.disabled(!scale.canEditScaleSettings)
                    }
                    if scale.brand == .timemore {
                        Button("refresh state") { scale.refreshState() }.disabled(scale.busy || scale.isDemo)
                    }
                    Button("disconnect") { scale.disconnect() }
                } header: { Text("connected scale") }
            } else {
                Section {
                    HStack {
                        if isBusyConnecting || [.searching, .reconnecting].contains(scale.phase) {
                            ProgressView().tint(CalmPalette.accent).fixedSize()
                        }
                        Text(scale.status)
                    }
                    ForEach(scale.nearby) { device in
                        Button(device.name) { scale.choose(device.id) }.disabled(isBusyConnecting)
                    }
                    if !scale.needsBluetoothSettings {
                        Button("search again", action: search).disabled(isBusyConnecting)
                    }
                } header: { Text("nearby scales") } footer: {
                    Text(handoff.inUseElsewhere
                         ? "your iphone is using the scale. leave dot remote there first."
                         : "wake your scale and close other scale apps.")
                }
            }
        }
        .textCase(nil)
        .onAppear { if !scale.isConnected { search() } }
    }

    private func search() {
        scale.startDiscovery()
        handoff.requestScale()
    }
}
