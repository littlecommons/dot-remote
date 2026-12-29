import ScaleCore
import SwiftUI

struct SettingsView: View {
    @Bindable var scale: ScaleController
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var selectedUnit: WeightUnit = .grams
    #if os(iOS)
    @AppStorage(BrewActivity.enabledKey) private var staysConnected = true
    #endif
    @State private var showingWeights = false

    private var validName: Bool { (try? ScaleDeviceName(name)) != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("scale name", text: $name)
                        .accessibilityLabel("scale name")
                    HStack {
                        Text("\(name.utf8.count)/16 bytes").font(.caption).foregroundStyle(CalmTheme.secondary)
                        Spacer()
                        Button("save name") { scale.changeName(name) }
                            .disabled(!scale.canEditScaleSettings || !validName || name == scale.deviceName)
                    }
                    Picker("unit", selection: $selectedUnit) {
                        Text("grams").tag(WeightUnit.grams)
                        Text("ounces").tag(WeightUnit.ounces)
                    }
                    .disabled(!scale.canEditScaleSettings)
                } header: { Text("scale") } footer: {
                    Text(!scale.isConnected ? "connect your scale to change its name or units."
                         : scale.hasScaleSettings ? "name and units are saved on the scale. finish the current brew before changing them."
                         : "change this scale's name and units on the scale itself.")
                }
                .listRowBackground(CalmTheme.surface)

                Section {
                    Button("saved weights", systemImage: "cup.and.saucer") { showingWeights = true }
                }
                .listRowBackground(CalmTheme.surface)

                Section("brewing") {
                    Toggle("auto brew", isOn: $scale.autoEnabled)
                        .accessibilityIdentifier("autoBrewEnabled")
                }
                .listRowBackground(CalmTheme.surface)
                #if os(iOS)
                Section {
                    Toggle("stay connected in background", isOn: $staysConnected)
                        .accessibilityIdentifier("backgroundConnection")
                } footer: {
                    Text("shows weight and shot time on your lock screen and apple watch. disconnects after 5 minutes without use.")
                }
                .listRowBackground(CalmTheme.surface)
                #endif
                if let message = scale.message {
                    Section { Text(message).foregroundStyle(CalmTheme.secondary) }
                        .listRowBackground(CalmTheme.surface)
                }
                Section {
                    Link(destination: URL(string: "https://littlecommons.org")!) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("made by little commons").foregroundStyle(CalmTheme.accent)
                            Text("small, free apps with open code").font(.footnote).foregroundStyle(CalmTheme.secondary)
                        }
                    }
                    .accessibilityIdentifier("littleCommonsLink")
                    Link("source code", destination: URL(string: "https://github.com/littlecommons/dot-remote")!)
                        .foregroundStyle(CalmTheme.accent)
                    Link(destination: URL(string: "mailto:dot@littlecommons.org?subject=dot%20remote")!) {
                        LabeledContent {
                            Text(verbatim: "dot@littlecommons.org").font(.footnote).foregroundStyle(CalmTheme.secondary)
                        } label: { Text("contact us").foregroundStyle(CalmTheme.accent) }
                    }
                    .accessibilityIdentifier("contactLink")
                } header: { Text("about") }
                .listRowBackground(CalmTheme.surface)

                Section("also by little commons") {
                    ForEach(LittleCommonsApp.others) { app in
                        Link(destination: app.page) {
                            HStack(spacing: 12) {
                                Image(decorative: "Logo-\(app.name)")
                                    .resizable()
                                    .frame(width: 48, height: 48)
                                    .clipShape(.rect(cornerRadius: 11))
                                    .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(CalmTheme.rule) }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(app.name).foregroundStyle(CalmTheme.accent)
                                    Text(app.summary).font(.footnote).foregroundStyle(CalmTheme.secondary)
                                }
                            }
                        }
                        .accessibilityLabel("\(app.name), \(app.summary)")
                    }
                }
                .listRowBackground(CalmTheme.surface)

                Section {
                    Link("TIMEMORE's scale protocol", destination: URL(string: "https://github.com/TIMEMORE-COFFEE/open-scale-protocol")!)
                        .foregroundStyle(CalmTheme.accent)
                    Link("Acaia Open Protocol", destination: URL(string: "https://github.com/acaia/AcaiaSDK/tree/main/protocol")!)
                        .foregroundStyle(CalmTheme.accent)
                    Link("license, CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
                        .foregroundStyle(CalmTheme.accent)
                } header: { Text("credits") } footer: {
                    Text("reads scales using the open protocols by TIMEMORE and Acaia Corp., both under CC BY 4.0, and by BOOKOO. not made or endorsed by any of them.")
                }
                .listRowBackground(CalmTheme.surface)
            }
            .formStyle(.grouped)
            .textCase(nil)
            .scrollContentBackground(.hidden)
            .background(CalmTheme.canvas)
            .foregroundStyle(CalmTheme.ink)
            .calmTitle("settings")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("done") { dismiss() } } }
            .sheet(isPresented: $showingWeights) { SavedWeightsView(scale: scale) }
            .onAppear { name = scale.deviceName; selectedUnit = scale.snapshot.unit ?? .grams }
            .onChange(of: selectedUnit) { _, value in
                if value != scale.snapshot.unit { scale.changeUnit(value) }
            }
            .onChange(of: scale.deviceName) { _, value in name = value }
            .onChange(of: scale.snapshot.unit) { _, value in if let value { selectedUnit = value } }
            .onChange(of: scale.busy) { _, busy in
                if !busy, let value = scale.snapshot.unit { selectedUnit = value }
            }
        }
        .calmText()
        #if os(macOS)
        .frame(width: 430, height: 680)
        #endif
    }
}

/// The other little commons apps. Built in, so nothing is loaded from the
/// internet: each needs a "Logo-<name>" image in the asset catalog. Each page
/// carries its own App Store link.
private struct LittleCommonsApp: Identifiable {
    let name: String
    let summary: String
    let page: URL
    var id: String { name }

    static let others = [
        LittleCommonsApp(name: "demora", summary: "makes changes to your screen-time rules wait",
                         page: URL(string: "https://littlecommons.org/demora/")!),
        LittleCommonsApp(name: "dian", summary: "a paper-like journal for your days",
                         page: URL(string: "https://littlecommons.org/dian/")!),
        LittleCommonsApp(name: "abcdash", summary: "how fast can you type the alphabet?",
                         page: URL(string: "https://littlecommons.org/abcdash/")!),
    ]
}
