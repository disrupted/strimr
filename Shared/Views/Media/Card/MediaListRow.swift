import SwiftUI

struct MediaListRowMetrics {
    let posterSize: CGSize
    let wideSize: CGSize
    let summaryLineLimit: Int
    let spacing: CGFloat

    init(sizeClass: UserInterfaceSizeClass?) {
        #if os(macOS)
            posterSize = CGSize(width: 80, height: 120)
            wideSize = CGSize(width: 160, height: 90)
            summaryLineLimit = 3
            spacing = 16
        #else
            if sizeClass == .compact {
                posterSize = CGSize(width: 60, height: 90)
                wideSize = CGSize(width: 120, height: 68)
                summaryLineLimit = 2
                spacing = 12
            } else {
                posterSize = CGSize(width: 80, height: 120)
                wideSize = CGSize(width: 160, height: 90)
                summaryLineLimit = 3
                spacing = 16
            }
        #endif
    }

    var verticalPadding: CGFloat {
        10
    }

    /// Fixed on tvOS so placeholders keep `scrollTo(index)` and the character column aligned.
    var rowHeight: CGFloat {
        posterSize.height + verticalPadding * 2
    }
}

/// Full-width focus effect for list rows on tvOS.
struct MediaListRowHighlight: ViewModifier {
    let isFocused: Bool

    private let padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
    }
}

struct MediaListRow: View {
    @Environment(ServerRegistry.self) private var registry
    @Environment(MediaServices.self) private var scopedServices: MediaServices?
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(\.horizontalSizeClass) private var sizeClass

    let media: MediaDisplayItem
    let onTap: () -> Void

    private var metrics: MediaListRowMetrics {
        MediaListRowMetrics(sizeClass: sizeClass)
    }

    private var isHighlighted: Bool {
        false
    }

    private var artworkSize: CGSize {
        media.usesWideListArtwork ? metrics.wideSize : metrics.posterSize
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: metrics.spacing) {
                artwork
                details
                    .frame(maxWidth: .infinity, alignment: .leading)
                WatchStatusBadge(media: media)
            }
            .padding(.vertical, metrics.verticalPadding)
            .modifier(MediaListRowHighlight(isFocused: isHighlighted))

            Divider()
                .padding(.leading, artworkSize.width + metrics.spacing)
        }
        .contentShape(Rectangle())
        .offlineAvailability(of: media)
        .onTapGesture(perform: onTap)
    }

    private var artwork: some View {
        ItemArtworkView(
            services: registry.services(for: media, scoped: scopedServices),
            kind: media.usesWideListArtwork ? .art : .thumb,
            media: media,
        )
        .frame(width: artworkSize.width, height: artworkSize.height)
        .mediaArtworkStyle(.compact)
        .overlay(alignment: .bottom) {
            if let progress = media.viewProgressPercentage.map({ $0 / 100 }) {
                CardProgressBar(progress: progress)
                    .padding(.horizontal, 6)
                    .padding(.bottom, 6)
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(media.displayTitle(spoilerProtection: settingsManager.interface.spoilerProtection))
                .font(.rowTitle)
                .foregroundStyle(.textPrimary)
                .lineLimit(2)
            if let subtitle = media.listSubtitle {
                Text(subtitle)
                    .font(.facts)
                    .foregroundStyle(.textSecondary)
                    .lineLimit(1)
            }
            if let metadata = media.listMetadataLine {
                Text(metadata)
                    .font(.cardMetadata)
                    .foregroundStyle(.textTertiary)
                    .lineLimit(1)
            }
            summary
                .padding(.top, 2)
        }
    }

    @ViewBuilder
    private var summary: some View {
        if media.playableItem?.shouldHideSpoilerSummary(at: settingsManager.interface.spoilerProtection) == true {
            Label("media.spoilerProtection.summaryHidden", systemImage: "eye.slash")
                .font(.cardMetadata)
                .foregroundStyle(.textTertiary)
                .lineLimit(1)
        } else if let summary = media.summary, !summary.isEmpty {
            Text(summary)
                .font(.cardMetadata)
                .foregroundStyle(.textSecondary)
                .lineLimit(metrics.summaryLineLimit)
        }
    }
}
