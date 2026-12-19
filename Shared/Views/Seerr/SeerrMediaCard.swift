import SwiftUI

struct SeerrMediaCard: View {
    let media: SeerrMedia
    let height: CGFloat?
    let width: CGFloat?
    let showsLabels: Bool
    let onTap: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(SettingsManager.self) private var settingsManager
    #if os(macOS)
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isFocused = false
    #endif

    private let aspectRatio: CGFloat = 2 / 3

    init(
        media: SeerrMedia,
        height: CGFloat? = nil,
        width: CGFloat? = nil,
        showsLabels: Bool = true,
        onTap: @escaping () -> Void,
    ) {
        self.media = media
        self.height = height
        self.width = width
        self.showsLabels = showsLabels
        self.onTap = onTap
    }

    private var size: CGSize {
        let defaultHeight = LayoutMetrics.baseCardHeight(for: .portrait, sizeClass: sizeClass)
            * settingsManager.interface.posterSize.scale
        let resolvedHeight = height ?? (width.map { $0 / aspectRatio } ?? defaultHeight)
        return CGSize(width: width ?? resolvedHeight * aspectRatio, height: resolvedHeight)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: LayoutMetrics.cardLabelSpacing) {
            SeerrMediaArtworkView(media: media, width: size.width, height: size.height)
            #if os(macOS)
                .cardFocusStyle(isFocused: isFocused)
            #endif

            if showsLabels {
                labels
            }
        }
        .frame(width: size.width, alignment: .leading)
        #if os(macOS)
            .contentShape(Rectangle())
            .onHover { isFocused = $0 }
        #endif
            .onTapGesture(perform: onTap)
    }

    private var labels: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(media.displayTitle)
                .font(.cardTitle)
                .foregroundStyle(.textPrimary)
                .lineLimit(1)
            Text(media.year.map(String.init) ?? "")
                .font(.cardMetadata)
                .foregroundStyle(.textSecondary)
                .lineLimit(1)
        }
        #if os(macOS)
        // Follows the bottom edge of the focused artwork so the lifted card does not cover its caption.
        .offset(y: isFocused && !reduceMotion ? size.height * (CardFocusStyle.focusedScale - 1) / 2 : 0)
        .animation(Motion.animation(Motion.focusScale, reduceMotion: reduceMotion), value: isFocused)
        #endif
    }
}
