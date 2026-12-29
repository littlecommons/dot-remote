import ScaleCore
import SwiftUI

struct ConnectionView: View {
    @Bindable var scale: ScaleController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if scale.isConnected {
                        Section {
                            Label(scale.deviceName, systemImage: "checkmark.circle.fill")
                            if scale.brand == .timemore {
                                Button("refresh state") { scale.refreshState() }.disabled(scale.busy || scale.isDemo)
                                    .foregroundStyle(CalmTheme.accent)
                            }
                            Button("disconnect") { scale.disconnect() }.foregroundStyle(CalmTheme.accent)
                        } header: { Text("connected scale") }
                    } else {
                        Section {
                            HStack {
                                if [.searching, .reconnecting, .connecting, .identifying].contains(scale.phase) { ProgressView() }
                                Text(scale.status)
                            }
                            if let message = scale.message, message != scale.status {
                                Text(message).foregroundStyle(CalmTheme.secondary)
                            }
                            ForEach(scale.nearby) { device in
                                Button { scale.choose(device.id) } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(verbatim: device.name)
                                            Text(verbatim: device.brand.displayName).font(.footnote).foregroundStyle(CalmTheme.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "cellularbars", variableValue: signalLevel(device.signal))
                                            .foregroundStyle(CalmTheme.accent)
                                            .accessibilityLabel(device.signal > -70 ? "strong signal" : "weak signal")
                                    }
                                    .padding(.vertical, 6)
                                }
                                .disabled(scale.phase == .connecting || scale.phase == .identifying)
                            }
                            if scale.needsBluetoothSettings {
                                #if os(iOS)
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    Link("open settings", destination: url)
                                }
                                #endif
                            } else {
                                Button("search again") { scale.startDiscovery() }
                                    .foregroundStyle(CalmTheme.accent)
                                    .disabled(scale.phase == .connecting || scale.phase == .identifying)
                            }
                        } header: { Text("nearby scales") } footer: {
                            Text("wake your scale and close other scale apps, then choose it here.")
                        }
                    }
                    if !scale.isConnected {
                        Section {
                            LabeledContent("Timemore Dot") { Text("tested") }
                            LabeledContent("Timemore Basic3 Link") { Text("not tried yet") }
                            LabeledContent("Bookoo Mini and Ultra") { Text("not tried yet") }
                            LabeledContent("acaia") { Text("not tried yet") }
                            Link("tell us about your scale", destination: URL(string: "mailto:dot@littlecommons.org?subject=my%20scale")!)
                                .foregroundStyle(CalmTheme.accent)
                        } header: { Text("works with") } footer: {
                            Text("the others follow their maker's published protocol, but have not been tried with a real scale yet.")
                        }
                    }
                    if !scale.model.isEmpty {
                        Section("device") {
                            LabeledContent("model", value: scale.model)
                            LabeledContent("firmware", value: scale.firmware.isEmpty ? "unknown" : scale.firmware)
                            if !scale.manufacturer.isEmpty { LabeledContent("manufacturer", value: scale.manufacturer) }
                        }
                    }
                    if scale.isConnected, scale.brand == .timemore, !scale.model.isEmpty {
                        Section {
                            LabeledContent("packet checksum", value: checksumStatus)
                            if scale.rejectedPackets > 0 {
                                LabeledContent("rejected packets", value: "\(scale.rejectedPackets)")
                            }
                        } header: { Text("diagnostics") } footer: {
                            Text(scale.model == "TES017" && scale.firmware == "v1.0.4"
                                 ? "this dot firmware omits packet checksums. the app still validates packet structure and value ranges."
                                 : "checksums are validated strictly. zero-checksum compatibility has only been verified on firmware v1.0.4.")
                        }
                    }
                }
                .listRowBackground(CalmTheme.surface)
            }
            .formStyle(.grouped)
            .textCase(nil)
            .scrollContentBackground(.hidden)
            .background(CalmTheme.canvas)
            .foregroundStyle(CalmTheme.ink)
            .calmTitle("your scale")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("done") { dismiss() } } }
            .onAppear { if !scale.isConnected { scale.startDiscovery() } }
        }
        .calmText()
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 520)
        #endif
    }

    private func signalLevel(_ decibels: Int) -> Double { min(max(Double(decibels + 100) / 50, 0.1), 1) }

    private var checksumStatus: String {
        switch scale.snapshot.integrity {
        case .verified: "verified"
        case .unavailable: "unavailable"
        case nil: "checking"
        }
    }
}

private extension ScaleBrand {
    var displayName: String {
        switch self {
        case .timemore: "Timemore"
        case .bookoo: "Bookoo"
        case .acaia: "acaia"
        }
    }
}
