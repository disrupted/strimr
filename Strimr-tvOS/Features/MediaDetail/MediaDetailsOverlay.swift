import SwiftUI
import UIKit

/// The whole summary of a title with the user's rating, all scores and the file that would play.
final class MediaDetailsOverlay: HeroOverlayController {
    private static let width: CGFloat = 1434
    private static let summaryWidth: CGFloat = 1100
    /// Longer summaries use the whole width.
    private static let longSummary = 800
    private static let columnSpacing: CGFloat = 96
    private static let scoresWidth: CGFloat = 500
    private static let muted = UIColor(white: 1, alpha: 0.65)

    private let viewModel: MediaDetailViewModel
    private let media: MediaItem
    private let logoPath: String?
    private let environment: EnvironmentValues
    private let hero = MediaHeroTextView()
    private let text = OverflowingTextView()
    private let stars = RatingStarsField()

    init(
        viewModel: MediaDetailViewModel, media: MediaItem, logoPath: String?, pageColors: ShowPageColors?,
        environment: EnvironmentValues,
    ) {
        self.viewModel = viewModel
        self.media = media
        self.logoPath = logoPath
        self.environment = environment
        super.init(backdrop: UIHostingController(
            rootView: MediaHeroBackgroundView(media: media, page: pageColors).environment(\.self, environment),
        ))
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        viewModel.canRate(media) ? [stars] : [text]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        stars.onSave = { [weak self] value in
            guard let self, let editor = viewModel.makeRatingEditor(for: media) else { return }
            editor.set(value)
            editor.finish()
        }
        showHero()
        showSummary()

        let top = stack([hero, text], .vertical, 28)
        top.alignment = .leading
        let line = UIView()
        line.backgroundColor = UIColor(white: 1, alpha: 0.14)
        let content = stack([top], .vertical, 52)
        if let columns = columns() {
            content.addArrangedSubview(line)
            content.addArrangedSubview(columns)
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        let isLong = (media.summary?.count ?? 0) > Self.longSummary
        NSLayoutConstraint.activate([
            hero.widthAnchor.constraint(equalTo: content.widthAnchor),
            text.widthAnchor.constraint(equalToConstant: isLong ? Self.width : Self.summaryWidth),
            line.heightAnchor.constraint(equalToConstant: 1),
            content.widthAnchor.constraint(equalToConstant: Self.width),
            content.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            content.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            content.topAnchor.constraint(greaterThanOrEqualTo: view.topAnchor, constant: Self.verticalInset),
        ])
    }

    /// Follows the rating when a save fails and it falls back.
    override func updateProperties() {
        super.updateProperties()
        stars.saved = viewModel.userRating(for: media)?.value ?? 0
    }

    private var spoilerProtection: SpoilerProtectionLevel {
        environment[SettingsManager.self]?.interface.spoilerProtection ?? .off
    }

    private func showHero() {
        hero.hidesSummary = true
        hero.show(
            MediaHeroTextContent(
                media: media, logoPath: logoPath, badges: [], reservesLines: false, namesStandardEdition: false,
                spoilerProtection: spoilerProtection,
                showsTitleLogo: environment[SettingsManager.self]?.interface.showsTitleLogo ?? true,
            ),
            services: environment[ServerRegistry.self]?.services(
                for: .playable(media), scoped: environment[MediaServices.self],
            ),
            animated: false,
        )
    }

    private func showSummary() {
        let isHidden = media.shouldHideSpoilerSummary(at: spoilerProtection)
        let summary = isHidden
            ? NSAttributedString.notice(String(localized: "media.spoilerProtection.summaryHidden"), symbol: "eye.slash")
            : NSAttributedString(string: media.summary ?? "")
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 6
        let styled = NSMutableAttributedString(attributedString: summary)
        styled.addAttributes([
            .font: UIFont.systemFont(ofSize: 27),
            .foregroundColor: UIColor(white: 1, alpha: 0.85),
            .paragraphStyle: paragraph,
        ], range: NSRange(location: 0, length: styled.length))
        text.show(styled)
        text.isHidden = styled.length == 0
    }

    // MARK: Columns

    private func columns() -> UIView? {
        var columns: [UIView] = []
        if viewModel.canRate(media) {
            columns.append(stars)
        }
        if !media.ratings.isEmpty {
            let scores = section("media.rating.scores", scores())
            let width = scores.widthAnchor.constraint(equalToConstant: Self.scoresWidth)
            width.priority = .defaultHigh
            width.isActive = true
            columns.append(scores)
        }
        let facts = fileFacts
        if facts.isEmpty {
            columns.append(UIView())
        } else {
            let file = section("media.fileInfo.file", stack(facts.map { fact($0.name, $0.value) }, .vertical, 14))
            file.alignment = .fill
            columns.append(file)
        }
        guard columns.count > 1 || !facts.isEmpty else { return nil }
        let row = stack(columns, .horizontal, Self.columnSpacing)
        row.alignment = .top
        return row
    }

    /// The scores of Rotten Tomatoes have a column of their own.
    private func scores() -> UIView {
        let columns: [[MediaRatingSource]] = [
            [.imdb, .tmdb, .jellyfinCommunity], [.rottenTomatoesCritic, .jellyfinCritics, .rottenTomatoesAudience],
        ]
        let views = columns.compactMap { sources -> UIView? in
            let scores = sources.compactMap { source in media.ratings.first { $0.source == source } }
            guard !scores.isEmpty else { return nil }
            let column = stack(scores.map(score), .vertical, 6)
            column.alignment = .leading
            return column
        }
        let row = stack(views, .horizontal, 64)
        row.alignment = .top
        return row
    }

    private func score(_ rating: MediaRating) -> UIView {
        let (iconHeight, slotWidth): (CGFloat, CGFloat) = switch rating.source {
        case .imdb: (22, 44)
        case .tmdb: (19, 44)
        default: (HeroRatingView.symbolHeight(rating.icon, side: 25), 29)
        }
        let icon = HeroRatingView.icon(rating.icon, height: iconHeight)
        let slot = UIView()
        icon.translatesAutoresizingMaskIntoConstraints = false
        slot.addSubview(icon)

        let value = UILabel()
        value.textColor = .white
        value.attributedText = HeroRatingView.text(rating.formattedValue, size: 28)
        let texts = stack([value], .horizontal, 9)
        texts.alignment = .firstBaseline
        // The logos of IMDb and TMDB already say their names.
        let caption: String.LocalizationValue? = switch rating.source {
        case .rottenTomatoesCritic, .jellyfinCritics: "media.rating.critics"
        case .rottenTomatoesAudience: "media.rating.audience"
        case .imdb, .tmdb, .jellyfinCommunity: nil
        }
        if let caption {
            texts.addArrangedSubview(label(String(localized: caption), 23, .regular, Self.muted))
        }

        let tile = stack([slot, texts], .horizontal, 10)
        tile.alignment = .center
        tile.isAccessibilityElement = true
        tile.accessibilityLabel = rating.accessibilityLabel
        NSLayoutConstraint.activate([
            tile.heightAnchor.constraint(equalToConstant: RatingStarsField.starSize),
            slot.widthAnchor.constraint(equalToConstant: slotWidth),
            slot.heightAnchor.constraint(equalTo: icon.heightAnchor),
            icon.centerXAnchor.constraint(equalTo: slot.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: slot.centerYAnchor),
        ])
        return tile
    }

    /// Only for a title that is a file itself, and whose tracks are loaded.
    private var fileFacts: [(name: String.LocalizationValue, value: String)] {
        guard viewModel.activeVersionID(for: media) != nil, let version = viewModel.selectedVersion else { return [] }
        var facts: [(name: String.LocalizationValue, value: String)] = [(
            "media.fileInfo.video",
            version.technicalLabel,
        )]
        if let audio = viewModel.selectedAudioFullLabel {
            facts.append(("media.fileInfo.audio", audio))
        }
        if !viewModel.subtitleTracks.isEmpty {
            facts.append(("media.fileInfo.subtitles", viewModel.selectedSubtitleTrackShortTitle))
        }
        let size = [version.totalSizeText, version.bitrateText].compactMap(\.self)
        if !size.isEmpty {
            facts.append(("media.fileInfo.size", size.joined(separator: " · ")))
        }
        return facts
    }

    private func fact(_ name: String.LocalizationValue, _ value: String) -> UIView {
        let title = label(String(localized: name), 24, .regular, Self.muted)
        title.widthAnchor.constraint(equalToConstant: 130).isActive = true
        title.adjustsFontSizeToFitWidth = true
        let text = label(value, 24, .medium, .white)
        text.numberOfLines = 2
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = stack([title, text], .horizontal, 0)
        row.alignment = .firstBaseline
        row.isAccessibilityElement = true
        row.accessibilityLabel = title.text
        row.accessibilityValue = value
        return row
    }

    // MARK: Building blocks

    private func section(_ title: String.LocalizationValue, _ content: UIView) -> UIStackView {
        let heading = label(String(localized: title), 24, .semibold, .white)
        heading.accessibilityTraits = .header
        let section = stack([heading, content], .vertical, 18)
        section.alignment = .leading
        return section
    }

    private func stack(_ views: [UIView], _ axis: NSLayoutConstraint.Axis, _ spacing: CGFloat) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = axis
        stack.spacing = spacing
        return stack
    }

    private func label(_ text: String, _ size: CGFloat, _ weight: UIFont.Weight, _ color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        return label
    }
}

/// Takes the height of its text as far as there is room. Only text that doesn't fit takes focus, to scroll it.
private final class OverflowingTextView: ReadingScrollView {
    private static let fade: CGFloat = 60
    private let label = UILabel()
    private let edges = CAGradientLayer()
    private var isScrollingByPress = false

    init() {
        super.init(step: 160)
        showsVerticalScrollIndicator = false
        label.numberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        let fits = heightAnchor.constraint(equalTo: contentLayoutGuide.heightAnchor)
        // Gives way before anything around it is squeezed.
        fits.priority = .init(600)
        NSLayoutConstraint.activate([
            fits,
            label.leadingAnchor.constraint(equalTo: contentLayoutGuide.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: contentLayoutGuide.trailingAnchor),
            label.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor),
            label.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor),
            label.widthAnchor.constraint(equalTo: frameLayoutGuide.widthAnchor),
        ])
    }

    func show(_ text: NSAttributedString) {
        label.attributedText = text
    }

    private var hiddenHeight: CGFloat {
        max(0, contentSize.height - bounds.height)
    }

    override var canBecomeFocused: Bool {
        hiddenHeight > 1
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard hiddenHeight > 1 else {
            layer.mask = nil
            return
        }
        let share = Self.fade / max(bounds.height, 1)
        let above = min(contentOffset.y / Self.fade, 1), below = min((hiddenHeight - contentOffset.y) / Self.fade, 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edges.frame = bounds
        edges.colors = [1 - above, 1, 1, 1 - below].map { UIColor(white: 0, alpha: $0).cgColor }
        edges.locations = [0, share, 1 - share, 1].map { NSNumber(value: $0) }
        layer.mask = edges
        CATransaction.commit()
    }

    /// The focus leaves only from the end of the text.
    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        guard context.previouslyFocusedView === self, context.focusHeading.contains(.down) else {
            return super.shouldUpdateFocus(in: context)
        }
        return !isScrollingByPress && contentOffset.y >= hiddenHeight - 1
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        isScrollingByPress = contentOffset.y < hiddenHeight - 1
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        isScrollingByPress = false
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        isScrollingByPress = false
        super.pressesCancelled(presses, with: event)
    }
}
