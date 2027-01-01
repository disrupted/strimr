import UIKit

struct MediaHeroTextContent: Equatable {
    enum Detail {
        /// While browsing: no ratings.
        case brief
        /// On the item's page: the main rating and the user's own.
        case page
        case full
    }

    var media: MediaItem
    var logoPath: String?
    var badges: [String]
    /// Keeps the room of lines the item has nothing for, so the page below stays still between items.
    var reservesLines: Bool
    var namesStandardEdition: Bool
    var hidesEdition = false
    var userRating: UserRating?
    var detail = Detail.brief
    var spoilerProtection: SpoilerProtectionLevel
    var showsTitleLogo: Bool
    /// Small label right above the title, such as why the home features the item.
    var eyebrow: String?
    /// Watched share of the item, from 0 to 1, drawn as a bar below the text.
    var resumeProgress: Double?
}

struct CatalogHeroTextContent: Equatable {
    var title: String
    var facts: MediaFacts
    var ratings: [MediaRating]
    var status: StatusBadge?
    var summary: String?
}

final class MediaHeroTextView: UIView {
    private static let textPrimary = UIColor.white
    private static let textSecondary = UIColor(white: 1, alpha: 0.65)
    private static let factsFont = UIFont.systemFont(ofSize: 24)
    private static let eyebrowFont = UIFont.systemFont(ofSize: 18, weight: .semibold)
    static let spacing: CGFloat = 12
    private static let progressSpacing: CGFloat = 20
    static let titleSpacing: CGFloat = 20
    /// Keeps the platter of a focused summary off the line above, and stays smaller than the gap to the rows below.
    static let summarySpacing: CGFloat = 16
    /// Where less than this is left, the gap above the summary would look as large as the one below it.
    private static let summaryMargin: CGFloat = 4
    private static let fadeOut: TimeInterval = 0.15
    private static let fadeIn: TimeInterval = 0.25
    private static let logoCacheLimit = 64
    private static var logoCache: [String: UIImage] = [:]

    /// Opens the details of the title. The summary takes focus for it even where nothing is cut off.
    var onExpandSummary: ((MediaItem) -> Void)? {
        didSet { updateExpansion() }
    }

    var onExpandCatalogSummary: (() -> Void)? {
        didSet { updateExpansion() }
    }

    /// Also where the summary can't take focus, so that the text stays in place when a detail page opens.
    var keepsFocusRoom = true {
        didSet {
            fitSummary()
        }
    }

    /// The share of a page's width its text takes. Only the line of facts and ratings may run further.
    static let pageTextShare: CGFloat = 0.6

    var textShare: CGFloat = 1 {
        didSet { updateTextWidths() }
    }

    var hidesSummary = false {
        didSet { fitSummary() }
    }

    /// Drops summary lines, down to none, when this height cannot hold the whole text block.
    var maxHeight: CGFloat? {
        didSet {
            if maxHeight != oldValue {
                fitSummary()
            }
        }
    }

    private let stack = UIStackView()
    private let titleBox = UIView()
    private let eyebrowLabel = UILabel()
    private let titleLabel = UILabel()
    private let logoView = UIImageView()
    private let secondaryLabel = UILabel()
    /// Keeps what follows in place while there is no secondary line.
    private let reservedLine = UILabel()
    private let metaRow = UIStackView()
    private let factsRow = UIStackView()
    private let factsLabel = UILabel()
    private let ratingsRow = UIStackView()
    private let summary = HeroSummaryControl()
    private let progressBar = HeroProgressBar()
    private var hasSummary = false
    private var summaryGap = MediaHeroTextView.summarySpacing
    private lazy var titleBoxHeight = titleBox.heightAnchor.constraint(
        equalToConstant: LayoutMetrics.heroLogoMaxSize.height,
    )
    private lazy var eyebrowAboveLogo = eyebrowLabel.bottomAnchor.constraint(
        equalTo: logoView.topAnchor, constant: -Self.spacing,
    )
    private lazy var eyebrowAboveTitle = eyebrowLabel.bottomAnchor.constraint(
        equalTo: titleLabel.topAnchor, constant: -Self.spacing,
    )
    private lazy var logoWidth = logoView.widthAnchor.constraint(equalToConstant: 0)
    private lazy var logoHeight = logoView.heightAnchor.constraint(equalToConstant: 0)
    private lazy var metaMinHeight = metaRow.heightAnchor.constraint(
        greaterThanOrEqualToConstant: max(Self.factsFont.lineHeight, HeroBadgeView.height),
    )

    private var textWidths: [NSLayoutConstraint] = []

    private var content: MediaHeroTextContent?
    private var shownCatalog: CatalogHeroTextContent?
    private var pending: MediaHeroTextContent?
    private var services: MediaServices?
    private var isFadingOut = false
    private var logoKey: String?
    private var logoTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        let logoSize = LayoutMetrics.heroLogoMaxSize

        titleLabel.font = .systemFont(ofSize: 56, weight: .bold)
        titleLabel.textColor = Self.textPrimary
        titleLabel.numberOfLines = 2
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7
        // Some logos are dark; a soft shadow keeps them readable on dark artwork without tinting them.
        logoView.layer.shadowOpacity = 0.4
        logoView.layer.shadowRadius = 8
        logoView.layer.shadowOffset = .zero
        titleBox.isAccessibilityElement = true
        titleBox.accessibilityTraits = .header
        eyebrowLabel.isHidden = true
        for view in [titleLabel, logoView, eyebrowLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            titleBox.addSubview(view)
        }

        secondaryLabel.font = .systemFont(ofSize: 24, weight: .semibold)
        secondaryLabel.textColor = Self.textPrimary
        reservedLine.font = secondaryLabel.font
        reservedLine.text = " "
        reservedLine.isHidden = true
        factsLabel.font = Self.factsFont
        factsLabel.textColor = Self.textSecondary
        factsLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        factsRow.spacing = 14
        ratingsRow.spacing = HeroRatingView.spacing
        metaRow.spacing = 24
        for row in [factsRow, ratingsRow, metaRow] {
            row.alignment = .center
        }
        metaRow.addArrangedSubview(factsRow)
        metaRow.addArrangedSubview(ratingsRow)

        summary.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if let media = content?.media {
                onExpandSummary?(media)
            } else {
                onExpandCatalogSummary?()
            }
        }, for: .primaryActionTriggered)

        summary.infoLine = metaRow
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = Self.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        progressBar.isHidden = true
        for view in [titleBox, secondaryLabel, metaRow, summary, progressBar, reservedLine] {
            stack.addArrangedSubview(view)
        }
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            // Fixed height so a tall logo or a two-line title never moves what follows.
            titleBoxHeight,
            titleLabel.leadingAnchor.constraint(equalTo: titleBox.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: titleBox.trailingAnchor),
            titleLabel.bottomAnchor.constraint(equalTo: titleBox.bottomAnchor),
            titleLabel.heightAnchor.constraint(lessThanOrEqualToConstant: logoSize.height),
            eyebrowLabel.leadingAnchor.constraint(equalTo: titleBox.leadingAnchor),
            eyebrowLabel.trailingAnchor.constraint(lessThanOrEqualTo: titleBox.trailingAnchor),
            logoView.leadingAnchor.constraint(equalTo: titleBox.leadingAnchor),
            logoView.bottomAnchor.constraint(equalTo: titleBox.bottomAnchor),
            logoWidth,
            logoHeight,
            metaRow.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
        ])
        updateTextWidths()
    }

    private func updateTextWidths() {
        NSLayoutConstraint.deactivate(textWidths)
        textWidths = [
            titleBox.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: textShare),
            secondaryLabel.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor, multiplier: textShare),
            summary.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: textShare),
        ]
        NSLayoutConstraint.activate(textWidths)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        [summary]
    }

    /// Fades out and back in when the item changes, so the outgoing and incoming text never overlap.
    func show(_ content: MediaHeroTextContent, services: MediaServices?, animated: Bool = true) {
        self.services = services
        guard content != self.content || pending != nil else { return }
        guard animated, let shown = self.content, shown.media.id != content.media.id, window != nil else {
            if isFadingOut {
                pending = content
            } else {
                apply(content)
            }
            return
        }
        pending = content
        guard !isFadingOut else { return }
        isFadingOut = true
        UIView.animate(withDuration: Self.fadeOut, delay: 0, options: .curveEaseIn) {
            self.stack.alpha = 0
        } completion: { _ in
            self.isFadingOut = false
            if let pending = self.pending {
                self.apply(pending)
            }
            self.layoutIfNeeded()
            self.stack.transform = CGAffineTransform(translationX: 0, y: 12)
            UIView.animate(withDuration: Self.fadeIn, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                self.stack.alpha = 1
                self.stack.transform = .identity
            }
        }
    }

    func show(eyebrow: String?, title: String, facts: String?, summary text: String?) {
        shownCatalog = nil
        content = nil
        pending = nil
        titleLabel.text = title
        titleBox.accessibilityLabel = [eyebrow, title].compactMap(\.self).joined(separator: ", ")
        applyEyebrow(eyebrow)
        logoKey = nil
        logoTask?.cancel()
        logoTask = nil
        setLogo(nil)
        secondaryLabel.isHidden = true
        factsRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        ratingsRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let facts {
            factsLabel.text = facts
            factsRow.addArrangedSubview(factsLabel)
        }
        factsRow.isHidden = facts == nil
        ratingsRow.isHidden = true
        metaMinHeight.isActive = false
        metaRow.isHidden = facts == nil
        let text = text.flatMap { $0.isEmpty ? nil : $0 }
        summary.setText(text)
        hasSummary = text != nil
        progressBar.isHidden = true
        fitSummary()
    }

    func show(catalog: CatalogHeroTextContent) {
        guard catalog != shownCatalog else { return }
        shownCatalog = catalog
        content = nil
        pending = nil
        titleLabel.text = catalog.title
        titleBox.accessibilityLabel = catalog.title
        applyEyebrow(nil)
        logoKey = nil
        logoTask?.cancel()
        logoTask = nil
        setLogo(nil)
        secondaryLabel.isHidden = true
        factsRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if !catalog.facts.tokens.isEmpty {
            factsLabel.text = catalog.facts.tokens.joined(separator: " · ")
            factsRow.addArrangedSubview(factsLabel)
        }
        if let contentRating = catalog.facts.contentRating {
            factsRow.addArrangedSubview(HeroBadgeView(text: contentRating))
        }
        factsRow.isHidden = factsRow.arrangedSubviews.isEmpty
        ratingsRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for rating in catalog.ratings {
            ratingsRow.addArrangedSubview(HeroRatingView(rating))
        }
        if let status = catalog.status {
            ratingsRow.addArrangedSubview(StatusBadgeView(status))
        }
        ratingsRow.isHidden = ratingsRow.arrangedSubviews.isEmpty
        metaMinHeight.isActive = true
        metaRow.isHidden = false
        let text = catalog.summary.flatMap { $0.isEmpty ? nil : $0 }
        summary.setText(text)
        hasSummary = true
        progressBar.isHidden = true
        fitSummary()
    }

    private func updateExpansion() {
        summary.opensDetails = onExpandSummary != nil
        summary.allowsExpansion = onExpandSummary != nil || onExpandCatalogSummary != nil
        fitSummary()
    }

    private func apply(_ content: MediaHeroTextContent) {
        shownCatalog = nil
        pending = nil
        self.content = content
        let media = content.media

        applyTitle(content)

        let showsSecondary = media.secondaryLabel != nil && media.type != .movie && media.type != .series
        secondaryLabel.text = if media.type == .episode {
            media.spoilerSafeTitle(at: content.spoilerProtection)
        } else {
            media.secondaryLabel
        }
        secondaryLabel.isHidden = !showsSecondary
        reservedLine.isHidden = showsSecondary || !content.reservesLines

        applyFacts(content)

        if media.shouldHideSpoilerSummary(at: content.spoilerProtection) {
            summary.setNotice(String(localized: "media.spoilerProtection.summaryHidden"), symbol: "eye.slash")
            hasSummary = true
        } else if let text = media.summary, !text.isEmpty {
            summary.setText(text)
            hasSummary = true
        } else {
            summary.setText(nil)
            summary.accessibilityLabel = [media.primaryLabel, factsLabel.text].compactMap(\.self)
                .joined(separator: ", ")
            hasSummary = content.reservesLines
        }

        progressBar.fraction = content.resumeProgress ?? 0
        progressBar.isHidden = content.resumeProgress == nil
        fitSummary()
    }

    private func fitSummary() {
        let hasSummary = hasSummary && !hidesSummary
        var lines = HeroSummaryControl.maxLines
        summaryGap = keepsFocusRoom ? Self.summarySpacing : Self.spacing
        if let maxHeight, hasSummary {
            summary.isHidden = true
            let others = stack.systemLayoutSizeFitting(
                CGSize(width: max(bounds.width, 1), height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel,
            ).height
            let fitting = { (gap: CGFloat) in
                min(
                    HeroSummaryControl.maxLines,
                    max(0, Int((maxHeight - others - gap) / HeroSummaryControl.lineHeight)),
                )
            }
            lines = fitting(Self.spacing)
            if fitting(summaryGap + Self.summaryMargin) < lines {
                summaryGap = Self.spacing
            }
        }
        // Without a summary its control still opens the details, with just the line above as its selection.
        let opensFromInfo = !hasSummary && !hidesSummary && onExpandSummary != nil && !metaRow.isHidden
        if opensFromInfo {
            summaryGap = 0
        }
        summary.lineLimit = opensFromInfo ? 0 : max(lines, 1)
        summary.isHidden = !opensFromInfo && (!hasSummary || lines == 0)
        let last = [summary, metaRow, secondaryLabel, titleBox].first { !$0.isHidden }
        for view in [titleBox, secondaryLabel, metaRow, summary] {
            let isLast = view === last && !progressBar.isHidden
            stack.setCustomSpacing(isLast ? Self.progressSpacing : spacing(after: view), after: view)
        }
    }

    private func spacing(after view: UIView) -> CGFloat {
        if view === titleBox {
            return Self.titleSpacing
        }
        if view === metaRow {
            return summaryGap
        }
        return Self.spacing
    }

    private func applyEyebrow(_ eyebrow: String?) {
        eyebrowLabel.isHidden = eyebrow == nil
        eyebrowLabel.attributedText = eyebrow.map {
            NSAttributedString(string: $0.uppercased(), attributes: [
                .font: Self.eyebrowFont,
                .kern: 1.2,
                .foregroundColor: Self.textSecondary,
            ])
        }
        let room = eyebrow == nil ? 0 : ceil(Self.eyebrowFont.lineHeight) + Self.spacing
        titleBoxHeight.constant = LayoutMetrics.heroLogoMaxSize.height + room
    }

    private func applyTitle(_ content: MediaHeroTextContent) {
        let media = content.media
        titleLabel.text = media.primaryLabel
        titleBox.accessibilityLabel = [content.eyebrow, media.primaryLabel].compactMap(\.self)
            .joined(separator: ", ")
        applyEyebrow(content.eyebrow)

        let path = content.showsTitleLogo ? content.logoPath : nil
        let key = path.map { Self.logoKey(for: media, path: $0) }
        guard key != logoKey else { return }
        logoKey = key
        logoTask?.cancel()
        logoTask = nil
        setLogo(key.flatMap { Self.logoCache[$0] })
        guard let key, let path, logoView.image == nil, let services else { return }
        logoTask = Task { [weak self] in
            guard let image = await Self.loadLogo(path: path, key: key, services: services),
                  let self, !Task.isCancelled, logoKey == key else { return }
            UIView.transition(with: titleBox, duration: 0.2, options: .transitionCrossDissolve) {
                self.setLogo(image)
            }
        }
    }

    private static func logoKey(for media: MediaItem, path: String) -> String {
        "\(media.serverIdentifier)|\(path)"
    }

    private static func loadLogo(path: String, key: String, services: MediaServices) async -> UIImage? {
        let size = LayoutMetrics.heroLogoMaxSize
        // Requested at twice the displayed size for 4K screens.
        guard let resource = try? await services.artwork.artwork(
            path: path, width: Int(size.width * 2), height: Int(size.height * 2),
        ), let image = await ArtworkResourceView.uiImage(for: resource) else { return nil }
        if logoCache.count >= logoCacheLimit {
            logoCache.removeAll()
        }
        logoCache[key] = image
        return image
    }

    /// So the hero shows the logo right away instead of the title first.
    static func preloadLogo(for media: MediaItem, services: MediaServices) async {
        guard let path = media.preferredLogoPath else { return }
        let key = logoKey(for: media, path: path)
        guard logoCache[key] == nil else { return }
        _ = await loadLogo(path: path, key: key, services: services)
    }

    private func setLogo(_ image: UIImage?) {
        logoView.image = image
        logoView.isHidden = image == nil
        titleLabel.isHidden = image != nil
        // The eyebrow sits right on the logo, however short the logo is.
        eyebrowAboveTitle.isActive = false
        eyebrowAboveLogo.isActive = false
        (image == nil ? eyebrowAboveTitle : eyebrowAboveLogo).isActive = true
        guard let image, image.size.width > 0, image.size.height > 0 else { return }
        let box = LayoutMetrics.heroLogoMaxSize
        let scale = min(box.width / image.size.width, box.height / image.size.height)
        logoWidth.constant = image.size.width * scale
        logoHeight.constant = image.size.height * scale
    }

    private func applyFacts(_ content: MediaHeroTextContent) {
        let media = content.media
        var facts = MediaFactsFormatter.facts(for: media, namesStandardEdition: content.namesStandardEdition)
        if content.hidesEdition {
            facts.tokens.removeAll { $0 == media.editionTitle }
        }

        factsRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if !facts.tokens.isEmpty {
            factsLabel.text = facts.tokens.joined(separator: " · ")
            factsRow.addArrangedSubview(factsLabel)
        }
        if let contentRating = facts.contentRating {
            let badge = HeroBadgeView(text: contentRating)
            badge.accessibilityLabel = String(localized: "media.detail.contentRating \(contentRating)")
            factsRow.addArrangedSubview(badge)
        }
        for badge in content.badges {
            factsRow.addArrangedSubview(HeroBadgeView(text: badge))
        }
        factsRow.isHidden = factsRow.arrangedSubviews.isEmpty

        ratingsRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let ratings = switch content.detail {
        case .brief: [MediaRating]()
        case .page: [media.mainRating].compactMap(\.self)
        case .full: media.ratings
        }
        for rating in ratings {
            ratingsRow.addArrangedSubview(HeroRatingView(rating))
        }
        if let userRating = content.userRating {
            ratingsRow.addArrangedSubview(Self.userRatingView(userRating))
        }
        ratingsRow.isHidden = ratingsRow.arrangedSubviews.isEmpty

        metaMinHeight.isActive = content.reservesLines
        metaRow.isHidden = factsRow.isHidden && ratingsRow.isHidden && !content.reservesLines
    }

    private static func userRatingView(_ rating: UserRating) -> UIView {
        let configuration = UIImage.SymbolConfiguration(pointSize: 18)
        let stars = (0 ..< RatingStarsLayout.starCount).map { index in
            let name = RatingStarsLayout.fill(ofStar: index, value: rating.value).systemImage
            let star = UIImageView(image: UIImage(systemName: name, withConfiguration: configuration))
            star.tintColor = textSecondary
            return star
        }
        let row = UIStackView(arrangedSubviews: stars)
        row.spacing = 2
        // A star's visual centre is below the centre of its bounds, so it looks low beside the logos.
        row.transform = CGAffineTransform(translationX: 0, y: -1)
        row.isAccessibilityElement = true
        row.accessibilityLabel = String(localized: "media.rating.mine")
        row.accessibilityValue = UserRating.accessibilityValue(rating.value)
        return row
    }
}

final class HeroBadgeView: UIView {
    private static let font = UIFont.systemFont(ofSize: 18, weight: .bold)
    private static let verticalPadding: CGFloat = 3

    static var height: CGFloat {
        font.lineHeight + verticalPadding * 2
    }

    init(text: String) {
        super.init(frame: .zero)
        let label = UILabel()
        label.font = Self.font
        label.textColor = UIColor(white: 1, alpha: 0.65)
        label.text = text
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        layer.borderWidth = 1
        layer.borderColor = UIColor(white: 1, alpha: 0.18).cgColor
        layer.cornerCurve = .continuous
        isAccessibilityElement = true
        accessibilityLabel = text
        setContentCompressionResistancePriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            label.topAnchor.constraint(equalTo: topAnchor, constant: Self.verticalPadding),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.verticalPadding),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }
}

private final class HeroProgressBar: UIView {
    private let fill = UIView()

    var fraction: Double = 0 {
        didSet { setNeedsLayout() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 1, alpha: 0.25)
        fill.backgroundColor = .white
        clipsToBounds = true
        addSubview(fill)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 360),
            heightAnchor.constraint(equalToConstant: 8),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        fill.layer.cornerRadius = bounds.height / 2
        let width = bounds.width * min(max(fraction, 0), 1)
        let isRightToLeft = effectiveUserInterfaceLayoutDirection == .rightToLeft
        fill.frame = CGRect(x: isRightToLeft ? bounds.width - width : 0, y: 0, width: width, height: bounds.height)
    }
}

/// The summary of a title. It takes focus where it opens more, together with the line of facts above it.
final class HeroSummaryControl: UIControl {
    static let maxLines = 3
    static let platterInsets = CGSize(width: 16, height: 10)
    private static let font = UIFont.systemFont(ofSize: 26)
    private static let textColor = UIColor(white: 1, alpha: 0.65)
    private static let pressedScale: CGFloat = 0.98

    static var lineHeight: CGFloat {
        font.lineHeight
    }

    var allowsExpansion = false {
        didSet { setNeedsLayout() }
    }

    /// Set where it opens more than the summary. Otherwise it takes focus only when it is cut off.
    var opensDetails = false {
        didSet { setNeedsLayout() }
    }

    var lineLimit = HeroSummaryControl.maxLines {
        didSet {
            guard lineLimit != oldValue else { return }
            label.numberOfLines = max(lineLimit, 1)
            minHeight.constant = Self.height(lines: lineLimit)
            setNeedsLayout()
        }
    }

    weak var infoLine: UIView?

    private let label = UILabel()
    private let platter = UIView()
    private var isCutOff = false
    private lazy var minHeight = heightAnchor.constraint(
        greaterThanOrEqualToConstant: Self.height(lines: Self.maxLines),
    )

    override init(frame: CGRect) {
        super.init(frame: frame)
        platter.backgroundColor = UIColor(white: 1, alpha: 0.14)
        platter.layer.cornerRadius = 20
        platter.layer.cornerCurve = .continuous
        platter.alpha = 0
        platter.isUserInteractionEnabled = false
        addSubview(platter)

        label.font = Self.font
        label.textColor = Self.textColor
        label.numberOfLines = lineLimit
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        isAccessibilityElement = true

        let hugsLabel = label.bottomAnchor.constraint(equalTo: bottomAnchor)
        hugsLabel.priority = .fittingSizeLevel
        NSLayoutConstraint.activate([
            hugsLabel,
            minHeight,
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.trailingAnchor.constraint(equalTo: trailingAnchor),
            label.topAnchor.constraint(equalTo: topAnchor),
            label.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeFocused: Bool {
        allowsExpansion && (opensDetails || isCutOff)
    }

    /// Only a view with a size takes focus.
    private static func height(lines: Int) -> CGFloat {
        max(1, ceil(font.lineHeight * CGFloat(lines)))
    }

    func setText(_ text: String?) {
        label.attributedText = nil
        label.text = text
        accessibilityLabel = text
        setNeedsLayout()
    }

    func setNotice(_ text: String, symbol: String) {
        label.attributedText = .notice(text, symbol: symbol)
        accessibilityLabel = text
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.layoutIfNeeded()
        let room = CGRect(x: 0, y: 0, width: label.bounds.width, height: bounds.height)
        let shown = label.textRect(forBounds: room, limitedToNumberOfLines: label.numberOfLines)
        let full = label.textRect(
            forBounds: CGRect(x: 0, y: 0, width: room.width, height: .greatestFiniteMagnitude),
            limitedToNumberOfLines: 0,
        )
        isCutOff = room.width > 0 && full.height > shown.height + 1
        accessibilityTraits = canBecomeFocused ? .button : .staticText
        platter.frame = selectedArea(textHeight: ceil(shown.height))
            .insetBy(dx: -Self.platterInsets.width, dy: -Self.platterInsets.height)
    }

    private func selectedArea(textHeight: CGFloat) -> CGRect {
        let text = CGRect(x: 0, y: 0, width: bounds.width, height: textHeight)
        guard let infoLine, !infoLine.isHidden else { return text }
        let info = infoLine.convert(infoLine.bounds, to: self)
        return textHeight > 0 ? text.union(info) : info
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        coordinator.addCoordinatedAnimations {
            self.platter.alpha = self.isFocused ? 1 : 0
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.type == .select }) else {
            super.pressesBegan(presses, with: event)
            return
        }
        setPressed(true)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: { $0.type == .select }) else {
            super.pressesEnded(presses, with: event)
            return
        }
        setPressed(false)
        sendActions(for: .primaryActionTriggered)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        setPressed(false)
        super.pressesCancelled(presses, with: event)
    }

    private func setPressed(_ pressed: Bool) {
        UIView.animate(withDuration: 0.12, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.transform = pressed ? CGAffineTransform(scaleX: Self.pressedScale, y: Self.pressedScale) : .identity
            self.pressInfoLine(pressed)
        }
    }

    /// Shrinks the line around the center of the summary, so both move as one.
    private func pressInfoLine(_ pressed: Bool) {
        guard let infoLine, let container = infoLine.superview else { return }
        guard pressed else {
            infoLine.transform = .identity
            return
        }
        let center = superview?.convert(center, to: container) ?? infoLine.center
        let shift = 1 - Self.pressedScale
        infoLine.transform = CGAffineTransform(
            translationX: (center.x - infoLine.center.x) * shift, y: (center.y - infoLine.center.y) * shift,
        ).scaledBy(x: Self.pressedScale, y: Self.pressedScale)
    }
}

extension NSAttributedString {
    static func notice(_ text: String, symbol: String) -> NSAttributedString {
        let attachment = NSTextAttachment(image: UIImage(systemName: symbol) ?? UIImage())
        let notice = NSMutableAttributedString(attachment: attachment)
        notice.append(NSAttributedString(string: "  \(text)"))
        return notice
    }
}

/// Spacing of the headers above the rows of detail pages.
enum DetailHeaderLayout {
    static let spacing: CGFloat = 32
    /// Leaves room under a focused summary, whose platter reaches past its text.
    static let actionsSpacing: CGFloat = 40
    /// With the room the first row keeps for its focused cards, as far as the rows are from each other.
    static let bottomSpacing: CGFloat = 56
}
