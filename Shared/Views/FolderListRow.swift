import SwiftUI

struct FolderListRow: View {
    let title: String
    let onTap: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass

    private var metrics: MediaListRowMetrics {
        MediaListRowMetrics(sizeClass: sizeClass)
    }

    private var isHighlighted: Bool {
        false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: metrics.spacing) {
                ZStack {
                    RoundedRectangle(cornerRadius: MediaArtworkMetrics.compactCornerRadius, style: .continuous)
                        .fill(.surfaceSubtle)
                    Image(systemName: "folder.fill")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.textTertiary)
                }
                .frame(width: metrics.posterSize.width, height: metrics.posterSize.height)

                Text(title)
                    .font(.rowTitle)
                    .foregroundStyle(.textPrimary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.facts.weight(.semibold))
                    .foregroundStyle(.textTertiary)
            }
            .padding(.vertical, metrics.verticalPadding)
            .modifier(MediaListRowHighlight(isFocused: isHighlighted))

            Divider()
                .padding(.leading, metrics.posterSize.width + metrics.spacing)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}
