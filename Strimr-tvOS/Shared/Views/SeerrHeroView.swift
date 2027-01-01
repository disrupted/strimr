import SwiftUI
import UIKit

struct SeerrHeroBackgroundView: View {
    let media: SeerrMedia

    var body: some View {
        // Keyed on the image: a page opened from another catalog starts from a placeholder without artwork.
        HeroBackdropView(key: heroImageURL) {
            await HeroBackdrop.load(url: heroImageURL)
        }
    }

    private var heroImageURL: URL? {
        TMDBImageService.backdropURL(path: media.backdropPath, width: 1400)
            ?? TMDBImageService.posterURL(path: media.posterPath, width: 780)
    }
}

struct SeerrHeroContentView: View {
    let media: SeerrMedia
    /// Scores loaded by the detail page; elsewhere only the TMDB vote that comes with the item is shown.
    var ratings: SeerrMediaRatings?
    var isDownloading = false
    /// Drops summary lines, down to none, when the height the hero is given cannot hold them all.
    var fitsSummaryToHeight = false

    var body: some View {
        HeroContentTransitionView(item: media) { media in
            SeerrHeroDetailsView(
                media: media,
                ratings: MediaRating.ratings(from: ratings, voteAverage: media.voteAverage),
                isDownloading: isDownloading || media.mediaInfo?.isDownloading == true,
                fitsSummaryToHeight: fitsSummaryToHeight,
            )
        }
    }
}

/// Same layout as the library hero: a title in the room of a logo, then facts, summary and availability.
private struct SeerrHeroDetailsView: View {
    let media: SeerrMedia
    let ratings: [MediaRating]
    let isDownloading: Bool
    let fitsSummaryToHeight: Bool
    private let summaryLineLimit = 3

    var body: some View {
        VStack(alignment: .leading, spacing: MediaHeroTextView.spacing) {
            // Fixed height so a two-line title never moves what follows during hero transitions.
            Text(media.displayTitle)
                .font(.heroTitle)
                .foregroundStyle(.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .frame(
                    maxWidth: .infinity,
                    minHeight: LayoutMetrics.heroLogoMaxSize.height,
                    maxHeight: LayoutMetrics.heroLogoMaxSize.height,
                    alignment: .bottomLeading,
                )
                .padding(.bottom, MediaHeroTextView.titleSpacing - MediaHeroTextView.spacing)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 24) {
                MediaFactsLine(facts: MediaFactsFormatter.facts(for: media))
                ratingsLine
                if let status = media.mediaInfo?.status {
                    SeerrAvailabilityBadgeView(status: status, showsLabel: true, isDownloading: isDownloading)
                }
            }

            if let overview = media.overview, !overview.isEmpty {
                HeightFittingLines(lineLimit: summaryLineLimit, isEnabled: fitsSummaryToHeight) { lineLimit in
                    Text(overview)
                        .font(.bodyText)
                        .foregroundStyle(.textSecondary)
                        .lineLimit(lineLimit)
                        .frame(minHeight: summaryLineHeight * CGFloat(lineLimit), alignment: .top)
                }
                .padding(.top, MediaHeroTextView.summarySpacing - MediaHeroTextView.spacing)
                .padding(.trailing, HeroSummaryControl.hintRoom)
            }
        }
    }

    private var summaryLineHeight: CGFloat {
        UIFont.systemFont(ofSize: 26).lineHeight
    }

    @ViewBuilder
    private var ratingsLine: some View {
        if !ratings.isEmpty {
            HeroRatings(ratings: ratings)
                .fixedSize()
        }
    }
}
