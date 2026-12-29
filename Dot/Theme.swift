import SwiftUI

enum CalmTheme {
    static let canvas = Color("CalmCanvas")
    static let surface = Color("CalmSurface")
    static let ink = Color("CalmInk")
    static let secondary = Color("CalmSecondary")
    static let accent = Color("CalmAccent")
    static let rule = Color("CalmRule")
    static let onAccent = Color("CalmOnAccent")
    /// The sage behind the live numbers, and what sits on it.
    static let field = Color("CalmField")
    static let track = Color("CalmTrack")
    static let fieldSecondary = Color("CalmFieldSecondary")
}

extension Font {
    /// The live numbers. Digits keep one width, so they do not shift as they change.
    static func numeral(_ size: Double) -> Font { .system(size: size, weight: .medium, design: .serif).monospacedDigit() }
}

struct CalmButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var prominent = false
    var height = 56.0

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font((height > 80 ? Font.title : .title3).weight(.medium))
            .lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: height)
            .foregroundStyle(prominent ? CalmTheme.onAccent : CalmTheme.ink)
            .background(prominent ? CalmTheme.accent : CalmTheme.field, in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
    }
}

extension View {
    /// Serif text in the app's colors. Sheets need it too: they start fresh.
    func calmText() -> some View {
        fontDesign(.serif).foregroundStyle(CalmTheme.ink).tint(CalmTheme.accent)
    }

    /// A sheet title in the same serif as the rest of the app.
    func calmTitle(_ title: String) -> some View {
        navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title).font(.system(.headline, design: .serif)).foregroundStyle(CalmTheme.ink)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .calmNavigationSurface(CalmTheme.canvas)
    }

    func calmNavigationSurface(_ color: Color) -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(color, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        #else
        self
        #endif
    }

    func decimalEntry() -> some View {
        #if os(iOS)
        keyboardType(.decimalPad)
        #else
        self
        #endif
    }
}
