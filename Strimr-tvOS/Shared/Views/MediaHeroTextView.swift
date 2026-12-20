import UIKit

struct MediaHeroTextContent: Equatable {
    var media: MediaItem
    var logoPath: String?
    var badges: [String]
    /// Keeps the room of lines the item has nothing for, so the page below stays still between items.
    var reservesLines: Bool
    var namesStandardEdition: Bool
    var userRating: UserRating?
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
    private static let spacing: CGFloat = 12
    private static let progressSpacing: CGFloat = 20
    private static let titleSpacing: CGFloat = 20
    private static let fadeOut: TimeInterval = 0.15
    private static let fadeIn: TimeInterval = 0.25
    private static let logoCacheLimit = 64
    private static var logoCache: [String: UIImage] = [:]

    /// A cut-off summary takes focus and opens in full only where this is set.
    var onExpandSummary: ((MediaItem) -> Void)? {
        didSet { updateExpansion() }
    }

    var onExpandCatalogSummary: (() -> Void)? {
        didSet { updateExpansion() }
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
    private let metaRow = UIStackView()
    private let factsRow = UIStackView()
    private let factsLabel = UILabel()
    private let ratingsRow = UIStackView()
    private let summary = HeroSummaryControl()
    private let progressBar = HeroProgressBar()
    private var hasSummary = false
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
        factsLabel.font = Self.factsFont
        factsLabel.textColor = Self.textSecondary
        factsLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        factsRow.spacing = 14
        ratingsRow.spacing = 16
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

        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = Self.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        progressBar.isHidden = true
        for view in [titleBox, secondaryLabel, metaRow, summary, progressBar] {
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
            titleBox.widthAnchor.constraint(equalTo: stack.widthAnchor),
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
            summary.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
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
            ratingsRow.addArrangedSubview(Self.ratingView(rating))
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
        secondaryLabel.text = if !showsSecondary {
            " "
        } else if media.type == .episode {
            media.spoilerSafeTitle(at: content.spoilerProtection)
        } else {
            media.secondaryLabel
        }
        secondaryLabel.isHidden = !showsSecondary && !content.reservesLines

        applyFacts(content)

        if media.shouldHideSpoilerSummary(at: content.spoilerProtection) {
            summary.setNotice(String(localized: "media.spoilerProtection.summaryHidden"), symbol: "eye.slash")
            hasSummary = true
        } else if let text = media.summary, !text.isEmpty {
            summary.setText(text)
            hasSummary = true
        } else {
            summary.setText(nil)
            hasSummary = content.reservesLines
        }

        progressBar.fraction = content.resumeProgress ?? 0
        progressBar.isHidden = content.resumeProgress == nil
        fitSummary()
    }

    private func fitSummary() {
        let hasSummary = hasSummary && !hidesSummary
        var lines = HeroSummaryControl.maxLines
        if let maxHeight, hasSummary {
            summary.isHidden = true
            let others = stack.systemLayoutSizeFitting(
                CGSize(width: max(bounds.width, 1), height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel,
            ).height
            let room = maxHeight - others - Self.spacing
            lines = min(lines, max(0, Int(room / HeroSummaryControl.lineHeight)))
        }
        summary.lineLimit = max(lines, 1)
        summary.isHidden = !hasSummary || lines == 0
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
        // The platter of a focused summary reaches past its text and would cover the line above.
        if view === metaRow, summary.allowsExpansion {
            return Self.spacing + HeroSummaryControl.platterInsets.height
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
        let key = path.map { "\(media.serverIdentifier)|\($0)" }
        guard key != logoKey else { return }
        logoKey = key
        logoTask?.cancel()
        logoTask = nil
        setLogo(key.flatMap { Self.logoCache[$0] })
        guard let key, let path, logoView.image == nil, let services else { return }
        let size = LayoutMetrics.heroLogoMaxSize
        logoTask = Task { [weak self] in
            // Requested at twice the displayed size for 4K screens.
            guard let resource = try? await services.artwork.artwork(
                      path: path, width: Int(size.width * 2), height: Int(size.height * 2),
                  ), let image = await ArtworkResourceView.uiImage(for: resource),
                  let self, !Task.isCancelled, logoKey == key else { return }
            if Self.logoCache.count >= Self.logoCacheLimit {
                Self.logoCache.removeAll()
            }
            Self.logoCache[key] = image
            UIView.transition(with: titleBox, duration: 0.2, options: .transitionCrossDissolve) {
                self.setLogo(image)
            }
        }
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
        let facts = MediaFactsFormatter.facts(for: media, namesStandardEdition: content.namesStandardEdition)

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
        for rating in media.ratings {
            ratingsRow.addArrangedSubview(Self.ratingView(rating))
        }
        if let userRating = content.userRating {
            ratingsRow.addArrangedSubview(Self.userRatingView(userRating))
        }
        ratingsRow.isHidden = ratingsRow.arrangedSubviews.isEmpty

        metaMinHeight.isActive = content.reservesLines
        metaRow.isHidden = factsRow.isHidden && ratingsRow.isHidden && !content.reservesLines
    }

    private static func ratingView(_ rating: MediaRating) -> UIView {
        let iconHeight: CGFloat = 18
        let icon = UIImageView()
        switch rating.source.icon {
        case let .asset(name):
            let image = UIImage(named: name)
            icon.image = image
            icon.contentMode = .scaleAspectFit
            let ratio = image.map { $0.size.width / max($0.size.height, 1) } ?? 1
            icon.heightAnchor.constraint(equalToConstant: iconHeight).isActive = true
            icon.widthAnchor.constraint(equalToConstant: iconHeight * ratio).isActive = true
        case let .system(name):
            icon.image = UIImage(
                systemName: name,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: iconHeight),
            )
            icon.tintColor = .systemYellow
        }
        let label = UILabel()
        label.font = .systemFont(ofSize: 24, weight: .medium)
        label.textColor = textSecondary
        label.text = rating.formattedValue
        let row = UIStackView(arrangedSubviews: [icon, label])
        row.spacing = 6
        row.alignment = .center
        row.isAccessibilityElement = true
        row.accessibilityLabel = rating.accessibilityLabel
        return row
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

private final class HeroBadgeView: UIView {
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

/// A summary that takes focus once it no longer fits its lines, with a "More" hint that opens it in full.
private final class HeroSummaryControl: UIControl {
    static let maxLines = 3
    private static let font = UIFont.systemFont(ofSize: 26)
    private static let textColor = UIColor(white: 1, alpha: 0.65)
    static let platterInsets = CGSize(width: 16, height: 12)

    static var lineHeight: CGFloat {
        font.lineHeight
    }

    var allowsExpansion = false {
        didSet {
            guard allowsExpansion != oldValue else { return }
            updateHintRoom()
        }
    }

    var lineLimit = HeroSummaryControl.maxLines {
        didSet {
            guard lineLimit != oldValue else { return }
            label.numberOfLines = lineLimit
            minHeight.constant = ceil(Self.font.lineHeight * CGFloat(lineLimit))
            setNeedsLayout()
        }
    }

    private lazy var minHeight = heightAnchor.constraint(
        greaterThanOrEqualToConstant: ceil(Self.font.lineHeight * CGFloat(Self.maxLines)),
    )
    // The hint keeps its room when hidden, so the text wraps the same whether or not it is cut off.
    private lazy var hintRoom = moreLabel.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 16)
    private lazy var fullWidth = label.trailingAnchor.constraint(equalTo: trailingAnchor)

    private let label = UILabel()
    private let moreLabel = UILabel()
    private let platter = UIView()
    private var isExpandable = false
    private var isTruncated = false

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
        moreLabel.attributedText = NSAttributedString(
            string: String(localized: "media.detail.summary.more").uppercased(),
            attributes: [
                .font: UIFont.systemFont(ofSize: 18, weight: .semibold),
                .kern: 1.2,
                .foregroundColor: UIColor.white,
            ],
        )
        moreLabel.alpha = 0
        moreLabel.setContentHuggingPriority(.required, for: .horizontal)
        moreLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        for view in [label, moreLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.isUserInteractionEnabled = false
            addSubview(view)
        }
        isAccessibilityElement = true

        let hugsLabel = label.bottomAnchor.constraint(equalTo: bottomAnchor)
        hugsLabel.priority = .fittingSizeLevel
        NSLayoutConstraint.activate([
            hugsLabel,
            minHeight,
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.topAnchor.constraint(equalTo: topAnchor),
            label.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            moreLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            moreLabel.lastBaselineAnchor.constraint(equalTo: label.lastBaselineAnchor),
        ])
        updateHintRoom()
    }

    private func updateHintRoom() {
        moreLabel.isHidden = !allowsExpansion
        hintRoom.isActive = false
        fullWidth.isActive = false
        (allowsExpansion ? hintRoom : fullWidth).isActive = true
        setNeedsLayout()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeFocused: Bool {
        allowsExpansion && isExpandable && isTruncated
    }

    func setText(_ text: String?) {
        label.attributedText = nil
        label.text = text
        isExpandable = text != nil
        accessibilityLabel = text
        setNeedsLayout()
    }

    func setNotice(_ text: String, symbol: String) {
        let attachment = NSTextAttachment(image: UIImage(systemName: symbol) ?? UIImage())
        let notice = NSMutableAttributedString(attachment: attachment)
        notice.append(NSAttributedString(string: "  \(text)"))
        label.attributedText = notice
        isExpandable = false
        accessibilityLabel = text
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        platter.frame = bounds.insetBy(dx: -Self.platterInsets.width, dy: -Self.platterInsets.height)
        let fullHeight = label.text.map {
            ($0 as NSString).boundingRect(
                with: CGSize(width: label.bounds.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: Self.font],
                context: nil,
            ).height
        } ?? 0
        let truncated = allowsExpansion && isExpandable && label.bounds.width > 0 && fullHeight > label.bounds
            .height + 1
        guard truncated != isTruncated else { return }
        isTruncated = truncated
        moreLabel.alpha = truncated ? 1 : 0
        accessibilityTraits = truncated ? .button : .staticText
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
            self.transform = pressed ? CGAffineTransform(scaleX: 0.98, y: 0.98) : .identity
        }
    }
}

/// Spacing of the headers above the rows of detail pages.
enum DetailHeaderLayout {
    static let spacing: CGFloat = 32
    /// Leaves room under a focused summary, whose platter reaches past its text.
    static let actionsSpacing: CGFloat = 40
    /// With the room each row keeps for its focused cards, sections are as far apart as the header is from the first.
    static let bottomSpacing: CGFloat = 56
    static let rowSpacing: CGFloat = 16
}
