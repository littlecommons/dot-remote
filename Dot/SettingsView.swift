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

                Section {
                    ForEach(LittleCommonsApp.others) { OtherAppLink(app: $0) }
                    Link(destination: URL(string: "https://littlecommons.org")!) {
                        HStack(spacing: 6) {
                            Text("little commons website")
                            Image(systemName: "arrow.up.right").imageScale(.small).accessibilityHidden(true)
                        }
                    }
                    .foregroundStyle(CalmTheme.accent)
                    .accessibilityHint("opens the browser")
                    .accessibilityIdentifier("littleCommonsLink")
                } header: {
                    HStack(spacing: 8) {
                        BirdLogo()
                        Text("also by little commons")
                    }
                    .accessibilityElement(children: .combine)
                }
                .listRowBackground(CalmTheme.surface)

                Section {
                    HStack(spacing: 20) {
                        RoundLink(title: "contact", symbol: "envelope",
                                  destination: "mailto:hello@littlecommons.org?subject=dot%20remote", hint: "writes an email")
                            .accessibilityIdentifier("contactLink")
                        RoundLink(title: "source code", symbol: "chevron.left.forwardslash.chevron.right",
                                  destination: "https://github.com/littlecommons/dot-remote", hint: "opens github in the browser")
                        RoundLink(title: "privacy policy", symbol: "hand.raised",
                                  destination: "https://littlecommons.org/dot-remote/privacy", hint: "opens the browser")
                    }
                    .frame(maxWidth: .infinity)
                }
                .listRowBackground(Color.clear)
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
/// internet: each needs a "Logo-<page>" image in the asset catalog. Each page
/// carries its own App Store link.
private struct LittleCommonsApp: Identifiable {
    let name: String
    let summary: String
    let page: String
    /// The logo file already has the icon's rounded shape and edge.
    var isShaped = false
    var id: String { page }
    var url: URL { URL(string: "https://littlecommons.org/\(page)/")! }

    static let others = [
        LittleCommonsApp(name: "demora", summary: "makes changes to your screen-time rules wait", page: "demora", isShaped: true),
        LittleCommonsApp(name: "roce", summary: "a racing game where touching the walls makes you faster", page: "roce"),
        LittleCommonsApp(name: "ladera", summary: "a coffee guide to follow while you pour", page: "ladera"),
        LittleCommonsApp(name: "dian", summary: "a paper-like journal for your days", page: "dian", isShaped: true),
        LittleCommonsApp(name: "abcdash", summary: "how fast can you type the alphabet?", page: "abcdash"),
        LittleCommonsApp(name: "so la", summary: "learn to read sheet music", page: "so-la"),
        LittleCommonsApp(name: "pinza", summary: "keeps track of your clothes and what needs a wash", page: "pinza"),
    ]
}

private struct OtherAppLink: View {
    let app: LittleCommonsApp

    var body: some View {
        Link(destination: app.url) {
            HStack(spacing: 12) {
                logo.frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).foregroundStyle(CalmTheme.accent)
                    Text(app.summary).font(.footnote).foregroundStyle(CalmTheme.secondary)
                }
                .multilineTextAlignment(.leading)
                // Left to itself, the list starts some of the lines under the logo.
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            }
        }
        .accessibilityLabel("\(app.name), \(app.summary)")
        .accessibilityHint("opens the browser")
    }

    @ViewBuilder private var logo: some View {
        let image = Image(decorative: "Logo-\(app.page)").resizable().interpolation(.high)
        if app.isShaped {
            image
        } else {
            image.clipShape(.rect(cornerRadius: 11))
                .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(CalmTheme.rule) }
        }
    }
}

/// The little commons bird in the color of the heading beside it, growing with the text.
private struct BirdLogo: View {
    @ScaledMetric(relativeTo: .headline) private var height = 16.0

    var body: some View {
        LittleCommonsBird()
            .stroke(style: StrokeStyle(lineWidth: height * LittleCommonsBird.line, lineCap: .round, lineJoin: .round))
            .frame(width: height * LittleCommonsBird.aspect, height: height)
            .accessibilityHidden(true)
    }
}

/// A link that shows only its icon, at a fixed size. VoiceOver reads the title,
/// and holding it at larger text sizes shows it enlarged.
private struct RoundLink: View {
    let title: String
    let symbol: String
    let destination: String
    let hint: String

    var body: some View {
        Link(destination: URL(string: destination)!) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(CalmTheme.ink)
                .frame(width: 60, height: 60)
                .background(CalmTheme.surface, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityHint(hint)
        .accessibilityShowsLargeContentViewer()
    }
}
