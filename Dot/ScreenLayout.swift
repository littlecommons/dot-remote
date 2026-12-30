import SwiftUI

/// How the main screen is arranged. It follows the window's size and the fold,
/// never the device, so it holds in Split View and while a window is resized.
struct ScreenLayout {
    enum Style {
        /// One column.
        case tall
        /// A phone on its side: little height, so everything sits in one row.
        case short
        /// Room for two columns side by side.
        case wide
    }

    let style: Style
    /// How much larger than on a phone the numbers can be.
    let zoom: Double
    let width: Double
    /// A half-open fold running top to bottom, to keep clear.
    let foldAcross: ClosedRange<CGFloat>?
    /// A half-open fold running side to side. Controls go below it.
    let foldDown: ClosedRange<CGFloat>?
    /// The empty height between the buttons and the home indicator.
    let roomBelowControls: Double
    /// How much higher the buttons sit for "by little commons". Only on a screen
    /// the size of an iPad or a page that scrolls. Anywhere else it uses the room
    /// there is, or stays away.
    let controlsLift: Double
    /// Whether "by little commons" fits there, clear of a fold through the middle.
    var showsMadeBy: Bool { roomBelowControls >= Self.madeByHeight && foldAcross == nil }
    private static let madeByHeight = 26.0

    init(_ screen: GeometryProxy, isAccessibilitySize: Bool) {
        let size = screen.size
        let fold = isAccessibilitySize ? nil : Self.fold(in: screen)
        width = size.width
        // The panel's own 8 points and the safe area, less the indicator's 14.
        let edges = screen.safeAreaInsets
        let room = 8 + (edges.bottom > 0 ? max(edges.bottom - 14, 0) : 0)
        let isTablet = min(size.width + edges.leading + edges.trailing, size.height + edges.top + edges.bottom) >= 700
        if isAccessibilitySize {
            // Everything scrolls, so it gets its own room at the end of the page.
            controlsLift = Self.madeByHeight - 8
            roomBelowControls = Self.madeByHeight
        } else {
            controlsLift = isTablet && fold == nil ? max(Self.madeByHeight - room, 0) : 0
            roomBelowControls = room + controlsLift
        }
        if let fold, fold.height > fold.width {
            foldAcross = fold.minX...fold.maxX
            foldDown = nil
        } else {
            foldAcross = nil
            foldDown = fold.map { $0.minY...$0.maxY }
        }

        if foldAcross != nil || (foldDown != nil && size.width >= 560) {
            style = .wide
        } else if size.width > size.height, !isAccessibilitySize {
            style = size.height >= 480 ? .wide : .short
        } else {
            style = .tall
        }

        let height = foldDown?.lowerBound ?? size.height
        zoom = switch style {
        case .tall: min(max(min(size.width / 390, size.height / 680), 1), 1.8)
        case .short: 1
        case .wide: min(max(min(size.width / 840, height / 520), 0.75), 1.6)
        }
    }

    /// The part of the screen the fold takes up, while it is bent.
    private static func fold(in screen: GeometryProxy) -> CGRect? {
        guard #available(iOS 27.1, macOS 27.1, *),
              let region = screen.reservedRegions(kind: .division).first(where: \.isActive) else { return nil }
        let margins = region.margins
        let area = CGRect(x: region.frame.minX - margins.leading, y: region.frame.minY - margins.top,
                          width: region.frame.width + margins.leading + margins.trailing,
                          height: region.frame.height + margins.top + margins.bottom)
            .intersection(CGRect(origin: .zero, size: screen.size))
        return area.isNull ? nil : area
    }
}

/// Two columns that leave a fold between them clear.
struct Columns<Leading: View, Trailing: View>: View {
    let layout: ScreenLayout
    /// The leading column's part of the width when there is no fold.
    let share: Double
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 0) {
            leading.frame(width: layout.foldAcross?.lowerBound ?? layout.width * share)
            if let fold = layout.foldAcross { Color.clear.frame(width: fold.upperBound - fold.lowerBound) }
            trailing.frame(maxWidth: .infinity)
        }
        .frame(maxHeight: .infinity)
    }
}
