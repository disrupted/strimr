import SwiftUI

/// Refreshes once a second, the rate of the engine's live telemetry, and only while it is on screen.
struct PlaybackStatisticsOverlay: View {
    let controller: PlayerController
    let viewModel: PlayerViewModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            PlaybackStatisticsPanel(
                statistics: controller.playbackStatistics(context: viewModel.playbackStatisticsContext),
            )
        }
        .allowsHitTesting(false)
    }
}

#if os(tvOS)
    /// A band across the top of the picture. The columns are fixed, so changing values never move anything.
    struct PlaybackStatisticsPanel: View {
        private static let columns: [[PlaybackStatistics.SectionKind]] = [
            [.playback, .network], [.video], [.audio, .subtitles],
        ]

        let statistics: PlaybackStatistics

        var body: some View {
            HStack(alignment: .top, spacing: 56) {
                ForEach(Array(columns.enumerated()), id: \.offset) { _, sections in
                    PlaybackStatisticsColumn(sections: sections)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            .font(.facts)
            .lineLimit(3)
            .padding(36)
            .overlayPanelSurface(
                in: RoundedRectangle(cornerRadius: LayoutMetrics.overlayCornerRadius, style: .continuous),
            )
            .accessibilityElement(children: .contain)
        }

        private var columns: [[PlaybackStatistics.Section]] {
            Self.columns
                .map { kinds in statistics.sections.filter { kinds.contains($0.kind) } }
                .filter { !$0.isEmpty }
        }
    }
#else
    /// Takes the fewest columns that fit the height it is offered, so it never runs off a short screen.
    struct PlaybackStatisticsPanel: View {
        let statistics: PlaybackStatistics

        var body: some View {
            ViewThatFits(in: .vertical) {
                panel(columns: 1)
                panel(columns: 2)
                panel(columns: 3)
            }
        }

        private func panel(columns count: Int) -> some View {
            HStack(alignment: .top, spacing: 24) {
                ForEach(Array(statistics.columns(count).enumerated()), id: \.offset) { _, sections in
                    PlaybackStatisticsColumn(sections: sections)
                        .frame(maxWidth: 400, alignment: .leading)
                }
            }
            .font(.cardMetadata)
            .lineLimit(2)
            .padding(14)
            .videoOverlayGlass(
                in: RoundedRectangle(cornerRadius: LayoutMetrics.overlayCornerRadius, style: .continuous),
            )
            .accessibilityElement(children: .contain)
        }
    }
#endif

private struct PlaybackStatisticsColumn: View {
    let sections: [PlaybackStatistics.Section]

    var body: some View {
        Grid(
            alignment: .leadingFirstTextBaseline,
            horizontalSpacing: Metrics.labelGap,
            verticalSpacing: Metrics.rowSpacing,
        ) {
            ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                GridRow {
                    header(section.kind)
                        .gridCellColumns(2)
                        .padding(.top, index == 0 ? 0 : Metrics.sectionSpacing)
                }

                ForEach(section.rows) { row in
                    GridRow {
                        Text(row.field.title)
                            .foregroundStyle(.textSecondary)
                        Text(row.value)
                        #if os(tvOS)
                            .fontWeight(.medium)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        #endif
                            .foregroundStyle(.textPrimary)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func header(_ kind: PlaybackStatistics.SectionKind) -> some View {
        #if os(tvOS)
            HStack(spacing: 14) {
                Text(kind.title)
                    .fontWeight(.semibold)
                    .foregroundStyle(.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Rectangle()
                    .fill(.white.opacity(0.2))
                    .frame(height: 1)
            }
            .padding(.bottom, 6)
        #else
            Text(kind.title)
                .eyebrowStyle()
                .foregroundStyle(.textTertiary)
        #endif
    }

    private enum Metrics {
        #if os(tvOS)
            static let labelGap: CGFloat = 20
            static let rowSpacing: CGFloat = 6
            static let sectionSpacing: CGFloat = 18
        #else
            static let labelGap: CGFloat = 12
            static let rowSpacing: CGFloat = 3
            static let sectionSpacing: CGFloat = 8
        #endif
    }
}
