import UIKit

struct MediaDetailHeroContent: Equatable {
    var media: MediaItem
    var logoPath: String?
    var badges: [String]
    /// Keeps the room of lines the item has nothing for, so the page below stays still between items.
    var reservesLines: Bool
    var namesStandardEdition: Bool
    var userRating: UserRating?
    var spoilerProtection: SpoilerProtectionLevel
    var showsTitleLogo: Bool
}

final class MediaDetailHeroView: UIView {
    private static let textPrimary = UIColor.white
    private static let textSecondary = UIColor(white: 1, alpha: 0.65)
    private static let factsFont = UIFont.systemFont(ofSize: 24)
    private static let fadeOut: TimeInterval = 0.15
    private static let fadeIn: TimeInterval = 0.25
    private static let logoCacheLimit = 64
    private static var logoCache: [String: UIImage] = [:]

    var onExpandSummary: ((MediaItem) -> Void)?

    private let stack = UIStackView()
    private let titleBox = UIView()
    private let titleLabel = UILabel()
    private let logoView = UIImageView()
    private let secondaryLabel = UILabel()
    private let metaRow = UIStackView()
    private let factsRow = UIStackView()
    private let factsLabel = UILabel()
    private let ratingsRow = UIStackView()
    private let summary = HeroSummaryControl()
    private lazy var logoWidth = logoView.widthAnchor.constraint(equalToConstant: 0)
    private lazy var logoHeight = logoView.heightAnchor.constraint(equalToConstant: 0)
    private lazy var metaMinHeight = metaRow.heightAnchor.constraint(
        greaterThanOrEqualToConstant: max(Self.factsFont.lineHeight, HeroBadgeView.height),
    )

    private var content: MediaDetailHeroContent?
    private var pending: MediaDetailHeroContent?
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
        for view in [titleLabel, logoView] {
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
            guard let self, let media = content?.media else { return }
            onExpandSummary?(media)
        }, for: .primaryActionTriggered)

        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [titleBox, secondaryLabel, metaRow, summary] {
            stack.addArrangedSubview(view)
        }
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            // Fixed height so a tall logo or a two-line title never moves what follows.
            titleBox.heightAnchor.constraint(equalToConstant: logoSize.height),
            titleBox.widthAnchor.constraint(equalTo: stack.widthAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: titleBox.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: titleBox.trailingAnchor),
            titleLabel.bottomAnchor.constraint(equalTo: titleBox.bottomAnchor),
            titleLabel.heightAnchor.constraint(lessThanOrEqualTo: titleBox.heightAnchor),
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
    func show(_ content: MediaDetailHeroContent, services: MediaServices?) {
        self.services = services
        guard content != self.content || pending != nil else { return }
        guard let shown = self.content, shown.media.id != content.media.id, window != nil else {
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

    private func apply(_ content: MediaDetailHeroContent) {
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
            summary.isHidden = false
        } else if let text = media.summary, !text.isEmpty {
            summary.setText(text)
            summary.isHidden = false
        } else {
            summary.setText(nil)
            summary.isHidden = !content.reservesLines
        }
    }

    private func applyTitle(_ content: MediaDetailHeroContent) {
        let media = content.media
        titleLabel.text = media.primaryLabel
        titleBox.accessibilityLabel = media.primaryLabel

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
        guard let image, image.size.width > 0, image.size.height > 0 else { return }
        let box = LayoutMetrics.heroLogoMaxSize
        let scale = min(box.width / image.size.width, box.height / image.size.height)
        logoWidth.constant = image.size.width * scale
        logoHeight.constant = image.size.height * scale
    }

    private func applyFacts(_ content: MediaDetailHeroContent) {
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

/// A summary that takes focus once it no longer fits its lines, with a "More" hint that opens it in full.
private final class HeroSummaryControl: UIControl {
    private static let font = UIFont.systemFont(ofSize: 26)
    private static let textColor = UIColor(white: 1, alpha: 0.65)
    private static let lineLimit = 3
    private static let platterInset: CGFloat = 16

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
        label.numberOfLines = Self.lineLimit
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
            heightAnchor.constraint(
                greaterThanOrEqualToConstant: ceil(Self.font.lineHeight * CGFloat(Self.lineLimit)),
            ),
            label.leadingAnchor.constraint(equalTo: leadingAnchor),
            label.topAnchor.constraint(equalTo: topAnchor),
            label.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            // The hint keeps its room when hidden, so the text wraps the same whether or not it is cut off.
            moreLabel.leadingAnchor.constraint(equalTo: label.trailingAnchor, constant: 16),
            moreLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            moreLabel.lastBaselineAnchor.constraint(equalTo: label.lastBaselineAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var canBecomeFocused: Bool {
        isExpandable && isTruncated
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
        platter.frame = bounds.insetBy(dx: -Self.platterInset, dy: -Self.platterInset)
        let fullHeight = label.text.map {
            ($0 as NSString).boundingRect(
                with: CGSize(width: label.bounds.width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: [.font: Self.font],
                context: nil,
            ).height
        } ?? 0
        let truncated = isExpandable && label.bounds.width > 0 && fullHeight > label.bounds.height + 1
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
