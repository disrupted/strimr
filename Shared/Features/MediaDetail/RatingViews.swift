import SwiftUI

/// Where a point falls on a row of five stars, in half stars.
enum RatingStarsLayout {
    static let starCount = 5

    /// The left half of a star gives the half star, the right half the full star; points past either end give the
    /// lowest or highest rating.
    static func value(atX x: CGFloat, starSize: CGFloat, spacing: CGFloat) -> Int {
        let step = starSize + spacing
        guard step > 0, x > 0 else { return UserRating.range.lowerBound }
        let index = min(Int(x / step), starCount - 1)
        let offset = x - CGFloat(index) * step
        return index * 2 + (offset < starSize / 2 ? 1 : 2)
    }

    enum Fill {
        case empty
        case half
        case full

        var systemImage: String {
            switch self {
            case .empty: "star"
            case .half: "star.leadinghalf.filled"
            case .full: "star.fill"
            }
        }
    }

    /// How much of the star at `index` a rating of `value` half stars fills.
    static func fill(ofStar index: Int, value: Int) -> Fill {
        switch value - index * 2 {
        case ...0: .empty
        case 1: .half
        default: .full
        }
    }

    static func width(starSize: CGFloat, spacing: CGFloat) -> CGFloat {
        CGFloat(starCount) * starSize + CGFloat(starCount - 1) * spacing
    }
}

extension UserRating {
    /// "3.5 stars out of 5", or "Not rated".
    static func accessibilityValue(_ value: Int) -> String {
        guard let rating = UserRating(value: value) else { return String(localized: "media.rating.unrated") }
        return String(localized: "media.rating.value \(rating.formattedStars)")
    }
}

#if !os(tvOS)
    struct RatingStarsView: View {
        /// Half stars, 0 when unrated.
        let value: Int
        let starSize: CGFloat
        let spacing: CGFloat

        var body: some View {
            HStack(spacing: spacing) {
                ForEach(0 ..< RatingStarsLayout.starCount, id: \.self) { index in
                    star(RatingStarsLayout.fill(ofStar: index, value: value))
                        .font(.system(size: starSize * 0.9, weight: .semibold))
                        .frame(width: starSize, height: starSize)
                }
            }
            .accessibilityHidden(true)
        }

        @ViewBuilder
        private func star(_ fill: RatingStarsLayout.Fill) -> some View {
            let image = Image(systemName: fill.systemImage)
            switch fill {
            case .empty:
                image.foregroundStyle(.textTertiary)
            case .half:
                image.foregroundStyle(.selectionAccent, .textTertiary)
            case .full:
                image.foregroundStyle(.selectionAccent)
            }
        }
    }

    /// Five stars set by tapping or dragging across them, adjustable by half a star with VoiceOver.
    struct RatingControl: View {
        let value: Int
        let onChange: (Int) -> Void
        var starSize: CGFloat = 40
        var spacing: CGFloat = 10

        var body: some View {
            RatingStarsView(value: value, starSize: starSize, spacing: spacing)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { drag in
                        onChange(RatingStarsLayout.value(atX: drag.location.x, starSize: starSize, spacing: spacing))
                    },
                )
                .accessibilityElement()
                .accessibilityLabel(Text("media.rating.title"))
                .accessibilityValue(Text(verbatim: UserRating.accessibilityValue(value)))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: onChange(min(value + 1, UserRating.range.upperBound))
                    case .decrement: onChange(max(value - 1, 0))
                    @unknown default: break
                    }
                }
        }
    }

    /// The compact sheet on iOS, the popover on macOS.
    struct RatingEditorView: View {
        let editor: RatingEditor
        #if os(iOS)
            @State private var contentHeight: CGFloat = 0
        #endif

        var body: some View {
            content
            #if os(iOS)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                .frame(maxHeight: .infinity, alignment: .top)
                .presentationDetents(contentHeight > 0 ? [.height(contentHeight)] : [.medium])
                .presentationDragIndicator(.visible)
            #else
                .frame(width: 320)
            #endif
                .onDisappear { editor.finish() }
        }

        private var content: some View {
            VStack(spacing: 16) {
                VStack(spacing: 4) {
                    Text("media.rating.title")
                        .font(.sectionTitle)
                        .foregroundStyle(.textPrimary)
                    Text(editor.item.title)
                        .font(.facts)
                        .foregroundStyle(.textSecondary)
                        .lineLimit(1)
                }

                RatingControl(value: editor.value) { editor.set($0) }

                Text(verbatim: editor.rating?.formattedStars ?? "–")
                    .font(.facts.monospacedDigit())
                    .foregroundStyle(.textSecondary)
                    .accessibilityHidden(true)

                // Hidden rather than removed, so the sheet keeps its height.
                Button("media.rating.clear", role: .destructive) {
                    editor.clear()
                }
                .opacity(editor.value > 0 ? 1 : 0)
                .disabled(editor.value == 0)
                .accessibilityHidden(editor.value == 0)
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity)
        }
    }
#endif

extension View {
    /// Shows the rating control for `editor`: a compact sheet on iOS, a popover on macOS, a side panel on tvOS.
    func ratingPresentation(_ editor: Binding<RatingEditor?>) -> some View {
        #if os(iOS)
            sheet(item: editor) { RatingEditorView(editor: $0) }
        #elseif os(macOS)
            popover(item: editor, arrowEdge: .bottom) { RatingEditorView(editor: $0) }
        #else
            uiKitPresentation(item: editor) { editor, _ in RatingPanelController.panel(for: editor) }
        #endif
    }
}
