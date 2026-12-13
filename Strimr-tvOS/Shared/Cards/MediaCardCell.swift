import SwiftUI
import UIKit

/// Card of the UIKit screens: artwork lifted by the system focus effect, over the app's caption lines.
final class MediaCardCell: UICollectionViewCell, UIContextMenuInteractionDelegate {
    enum Shape: Equatable {
        case portrait
        case landscape
        case episode
        case round

        var heightRatio: CGFloat {
            switch self {
            case .portrait: 1.5
            case .landscape, .episode: 9.0 / 16.0
            case .round: 1
            }
        }

        var artworkKind: MediaImageViewModel.ArtworkKind {
            switch self {
            case .portrait, .round: .cardThumb
            case .landscape, .episode: .cardArt
            }
        }

        /// Room on each side of the artwork, so the captions of a person can be wider than the photo.
        var artInset: CGFloat {
            self == .round ? (LayoutMetrics.castCardWidth - LayoutMetrics.castAvatarSize) / 2 : 0
        }

        var labelSpacing: CGFloat {
            self == .episode ? 16 : LayoutMetrics.cardLabelSpacing
        }

        /// The captions carry what the artwork cannot, so the setting that hides card labels does not apply.
        var alwaysShowsLabels: Bool {
            self == .episode || self == .round
        }

        fileprivate var captionLayout: MediaCardCaptionView.Layout {
            switch self {
            case .portrait, .landscape: .media
            case .episode: .episode
            case .round: .person
            }
        }
    }

    struct EpisodeDetails: Hashable {
        var eyebrow: String
        var artworkPath: String?
        var badge: String?
    }

    struct Style: Equatable {
        var shape = Shape.portrait
        var cardWidth: CGFloat
        var showsLabels = true

        var artSize: CGSize {
            Self.artSize(width: cardWidth, shape: shape)
        }

        var cellHeight: CGFloat {
            guard showsLabels || shape.alwaysShowsLabels else { return artSize.height }
            return artSize.height + shape.labelSpacing + shape.captionLayout.height
        }

        static func artSize(width: CGFloat, shape: Shape) -> CGSize {
            let artWidth = width - shape.artInset * 2
            return CGSize(width: artWidth, height: (artWidth * shape.heightRatio).rounded(.up))
        }
    }

    /// A card that shows a symbol instead of artwork, such as a folder.
    struct Tile {
        let symbol: String
        let title: String
        /// Shows the title under the symbol instead of under the card.
        var showsTitleInside = false
    }

    struct Context {
        let style: Style
        let services: MediaServices?
        let settings: SettingsManager?
        let scale: CGFloat
    }

    private static var placeholders: [String: UIImage] = [:]

    private let imageView = UIImageView()
    private let overlay = MediaCardOverlayView()
    private let caption = MediaCardCaptionView()
    private var shape = Shape.portrait
    private var loadTask: Task<Void, Never>?
    private var loadedKey: String?
    private(set) var media: MediaDisplayItem?
    var menu: (() -> UIMenu?)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        contentView.clipsToBounds = false
        isAccessibilityElement = true
        accessibilityTraits = .button
        imageView.adjustsImageWhenAncestorFocused = true
        imageView.contentMode = .scaleAspectFill
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlay.frame = imageView.overlayContentView.bounds
        imageView.overlayContentView.addSubview(overlay)
        addInteraction(UIContextMenuInteraction(delegate: self))
        contentView.addSubview(imageView)
        contentView.addSubview(caption)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadTask?.cancel()
        loadTask = nil
        loadedKey = nil
        media = nil
        menu = nil
    }

    func contextMenuInteraction(
        _: UIContextMenuInteraction,
        configurationForMenuAtLocation _: CGPoint,
    ) -> UIContextMenuConfiguration? {
        guard let menu = menu?() else { return nil }
        return UIContextMenuConfiguration(actionProvider: { _ in menu })
    }

    /// The art follows the cell rather than the configured width: a cell can be configured before its final layout.
    override func layoutSubviews() {
        super.layoutSubviews()
        let artSize = Style.artSize(width: contentView.bounds.width, shape: shape)
        imageView.frame = CGRect(origin: CGPoint(x: shape.artInset, y: 0), size: artSize)
        let top = artSize.height + shape.labelSpacing
        let frame = CGRect(
            x: 0, y: top, width: contentView.bounds.width, height: max(0, contentView.bounds.height - top),
        )
        caption.bounds.size = frame.size
        caption.center = CGPoint(x: frame.midX, y: frame.midY)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        let isFocused = isFocused
        layer.zPosition = isFocused ? 1 : 0
        coordinator.addCoordinatedAnimations { [self] in
            caption.setFocused(isFocused, lift: focusedLift)
        }
    }

    /// How far the bottom edge of the artwork moves down when the system lifts it.
    private var focusedLift: CGFloat {
        let lift = (imageView.focusedFrameGuide.layoutFrame.height - imageView.bounds.height) / 2
        return lift > 0 ? lift : imageView.bounds.height * 0.06
    }

    private func setShape(_ shape: Shape) {
        self.shape = shape
        imageView.masksFocusEffectToContents = shape == .round
        setNeedsLayout()
    }

    func configure(tile: Tile, context: Context) {
        media = nil
        setShape(context.style.shape)
        loadTask?.cancel()
        loadedKey = nil
        imageView.image = Self.placeholder(size: context.style.artSize)
        overlay.isHidden = false
        overlay.configure(symbol: tile.symbol, title: tile.showsTitleInside ? tile.title : nil)
        caption.isHidden = !context.style.showsLabels || tile.showsTitleInside
        caption.configure(layout: .media, title: tile.title, secondary: nil, tertiary: nil)
        caption.setFocused(isFocused, lift: focusedLift)
        accessibilityLabel = tile.title
        accessibilityValue = nil
    }

    /// A nil `media` shows the placeholder of an item that is still loading.
    func configure(media: MediaDisplayItem?, context: Context) {
        self.media = media
        let style = context.style
        setShape(style.shape)

        caption.isHidden = !style.showsLabels || media == nil
        overlay.isHidden = media == nil
        guard let media else {
            loadTask?.cancel()
            loadedKey = nil
            imageView.image = style.shape == .round
                ? Self.personPlaceholder(side: style.artSize.width)
                : Self.placeholder(size: style.artSize)
            accessibilityLabel = String(localized: "common.loading")
            accessibilityValue = nil
            return
        }

        let interface = context.settings?.interface
        let spoilerProtection = interface?.spoilerProtection ?? .off
        let remaining = media.playableItem?.remainingTimeText
        let isEpisode = media.playableItem?.type == .episode
        let secondary = media.cardSecondaryLabel(
            remainingTime: isEpisode ? nil : remaining,
            spoilerProtection: spoilerProtection,
        )
        let tertiary = media.cardTertiaryLabel(
            remainingTime: isEpisode ? remaining : nil,
            spoilerProtection: spoilerProtection,
        )
        let remainingTimeLine: MediaCardCaptionView.Line? = remaining == nil ? nil : isEpisode ? .tertiary : .secondary
        caption.configure(
            layout: .media,
            title: media.primaryLabel,
            secondary: secondary,
            tertiary: tertiary,
            dimmed: remainingTimeLine,
        )
        caption.setFocused(isFocused, lift: focusedLift)
        let hidesSpoiler = Self.imageModel(for: media, context: context).map { model in
            model.hidesSpoiler(
                at: model.spoilerProtection,
                landscape: model.landscapeEpisodeArtwork,
                portrait: model.portraitEpisodeArtwork,
            )
        } ?? false
        overlay.configure(
            media: media,
            showsBadge: interface?.showsWatchStatusBadges ?? true,
            hidesSpoiler: hidesSpoiler,
        )
        accessibilityLabel = [media.primaryLabel, secondary, tertiary]
            .compactMap(\.self)
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
        accessibilityValue = media.viewProgressPercentage.map {
            min(max($0 / 100, 0), 1).formatted(.percent.precision(.fractionLength(0)))
        }

        let key = "\(media.id)-\(style.artSize.width)x\(style.artSize.height)"
        load(key: key, placeholder: Self.placeholder(size: style.artSize), missingArtwork: media.type) {
            await Self.image(for: media, context: context)
        }
    }

    func configure(episode media: MediaDisplayItem, details: EpisodeDetails, context: Context) {
        self.media = media
        let style = context.style
        setShape(style.shape)
        caption.isHidden = false
        overlay.isHidden = false

        let interface = context.settings?.interface
        let spoilerProtection = interface?.spoilerProtection ?? .off
        let episode = media.playableItem
        let title = episode?.spoilerSafeTitle(at: spoilerProtection) ?? media.primaryLabel
        caption.configure(layout: .episode, title: title, secondary: details.eyebrow, tertiary: nil)
        caption.setFocused(isFocused, lift: focusedLift)
        overlay.configure(
            media: media,
            showsBadge: interface?.showsWatchStatusBadges ?? true,
            hidesSpoiler: episode?.isSpoilerProtected(at: spoilerProtection) ?? false,
            leadingBadge: details.badge,
        )
        accessibilityLabel = [details.badge, details.eyebrow, title].compactMap(\.self).joined(separator: ", ")
        accessibilityValue = media.viewProgressPercentage.map {
            min(max($0 / 100, 0), 1).formatted(.percent.precision(.fractionLength(0)))
        }

        let path = details.artworkPath
        load(
            key: "\(media.id)-\(path ?? "")",
            placeholder: Self.placeholder(size: style.artSize),
            missingArtwork: .episode,
        ) {
            await Self.image(path: path, context: context)
        }
    }

    func configure(person: CastMember, context: Context) {
        media = nil
        let style = context.style
        setShape(style.shape)
        caption.isHidden = false
        overlay.isHidden = true
        caption.configure(layout: .person, title: person.name, secondary: person.character, tertiary: nil)
        caption.setFocused(isFocused, lift: focusedLift)
        accessibilityLabel = [person.name, person.character].compactMap(\.self).joined(separator: ", ")
        accessibilityValue = nil

        let side = style.artSize.width
        let path = person.thumbPath
        load(
            key: "person-\(person.id)-\(path ?? "")",
            placeholder: Self.personPlaceholder(side: side),
            missingArtwork: nil,
        ) {
            await Self.image(path: path, context: context).map { Self.circular($0, side: side) }
        }
    }

    private func load(
        key: String,
        placeholder: UIImage,
        missingArtwork: MediaKind?,
        image: @escaping () async -> UIImage?,
    ) {
        guard loadedKey != key else { return }
        loadedKey = key
        loadTask?.cancel()
        imageView.image = placeholder
        overlay.showsMissingArtwork(nil)
        loadTask = Task { [weak self] in
            let image = await image()
            guard !Task.isCancelled, let self, loadedKey == key else { return }
            if let image {
                imageView.image = image
            } else {
                overlay.showsMissingArtwork(missingArtwork)
            }
        }
    }

    static func image(path: String?, context: Context) async -> UIImage? {
        guard let path, let services = context.services,
              let pixelSize = ArtworkPixelSize(displaySize: context.style.artSize, scale: context.scale),
              let resource = try? await services.artwork.artwork(
                  path: path,
                  width: pixelSize.width,
                  height: pixelSize.height,
              )
        else { return nil }
        return await ArtworkResourceView.uiImage(for: resource, pixelSize: pixelSize)
    }

    /// The focus effect follows the transparent corners, so a round photo is drawn round rather than masked.
    private static func circular(_ image: UIImage, side: CGFloat) -> UIImage {
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        return UIGraphicsImageRenderer(size: bounds.size).image { _ in
            UIBezierPath(ovalIn: bounds).addClip()
            let scale = max(side / image.size.width, side / image.size.height)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(
                x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height,
            ))
        }
    }

    private static func personPlaceholder(side: CGFloat) -> UIImage {
        let key = "person-\(side)"
        if let image = placeholders[key] {
            return image
        }
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        let symbol = UIImage(
            systemName: "person.fill",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: side * 0.4),
        )?.withTintColor(UIColor(Color.textTertiary), renderingMode: .alwaysOriginal)
        let image = UIGraphicsImageRenderer(size: bounds.size).image { _ in
            UIColor(white: 0.12, alpha: 1).setFill()
            UIBezierPath(ovalIn: bounds).fill()
            if let symbol {
                symbol.draw(at: CGPoint(x: (side - symbol.size.width) / 2, y: (side - symbol.size.height) / 2))
            }
        }
        placeholders[key] = image
        return image
    }

    /// The artwork decoded at the card's pixel size. Also used to load artwork ahead of the scroll.
    static func image(for media: MediaDisplayItem, context: Context) async -> UIImage? {
        guard let model = imageModel(for: media, context: context),
              let pixelSize = ArtworkPixelSize(displaySize: context.style.artSize, scale: context.scale)
        else { return nil }
        await model.load()
        guard let resource = model.resource else { return nil }
        return await ArtworkResourceView.uiImage(for: resource, pixelSize: pixelSize)
    }

    private static func imageModel(for media: MediaDisplayItem, context: Context) -> MediaImageViewModel? {
        guard let services = context.services else { return nil }
        let model = MediaImageViewModel(services: services, artworkKind: context.style.shape.artworkKind, media: media)
        if let interface = context.settings?.interface {
            model.spoilerProtection = interface.spoilerProtection
            model.landscapeEpisodeArtwork = interface.landscapeEpisodeArtwork
            model.portraitEpisodeArtwork = interface.portraitEpisodeArtwork
        }
        return model
    }

    /// The system only lifts an image view that has an image, so a card without artwork still needs one.
    private static func placeholder(size: CGSize) -> UIImage {
        let key = "\(size.width)x\(size.height)"
        if let image = placeholders[key] {
            return image
        }
        let format = UIGraphicsImageRendererFormat.preferred()
        format.preferredRange = .standard
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.12, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        placeholders[key] = image
        return image
    }
}

private final class MediaCardOverlayView: UIView {
    private let badge = UILabel()
    private let leadingBadge = UILabel()
    private let track = UIView()
    private let fill = UIView()
    private let missingArtwork = UIImageView()
    private let symbolTitle = UILabel()
    private var spoiler: UIView?
    private var progress: Double?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        badge.font = .systemFont(ofSize: 18, weight: .bold)
        badge.textColor = .white
        badge.textAlignment = .center
        badge.backgroundColor = UIColor(Color.badgeBackground)
        badge.clipsToBounds = true
        leadingBadge.font = badge.font
        leadingBadge.textColor = UIColor(Color.textPrimary)
        leadingBadge.textAlignment = .center
        leadingBadge.backgroundColor = UIColor(Color.badgeBackground)
        leadingBadge.clipsToBounds = true
        leadingBadge.isHidden = true
        track.backgroundColor = UIColor(Color.progressTrack)
        track.layer.cornerRadius = 2
        track.clipsToBounds = true
        fill.backgroundColor = UIColor(Color.progressFill)
        track.addSubview(fill)
        missingArtwork.tintColor = UIColor.white.withAlphaComponent(0.45)
        missingArtwork.contentMode = .center
        missingArtwork.isHidden = true
        symbolTitle.font = .preferredFont(forTextStyle: .headline)
        symbolTitle.textColor = UIColor(Color.textSecondary)
        symbolTitle.textAlignment = .center
        symbolTitle.numberOfLines = 2
        symbolTitle.isHidden = true
        addSubview(missingArtwork)
        addSubview(symbolTitle)
        addSubview(badge)
        addSubview(leadingBadge)
        addSubview(track)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(media: MediaDisplayItem, showsBadge: Bool, hidesSpoiler: Bool, leadingBadge: String? = nil) {
        self.leadingBadge.text = leadingBadge?.uppercased()
        self.leadingBadge.isHidden = leadingBadge == nil
        if hidesSpoiler, spoiler == nil {
            let indicator = Self.makeSpoilerIndicator()
            indicator.frame.origin = CGPoint(x: 8, y: 8)
            addSubview(indicator)
            spoiler = indicator
        }
        spoiler?.isHidden = !hidesSpoiler
        if !showsBadge {
            badge.isHidden = true
        } else if let remaining = media.remainingUnwatchedLeaves {
            badge.attributedText = nil
            badge.text = "\(remaining)"
            badge.isHidden = false
        } else if media.isFullyWatched {
            let configuration = UIImage.SymbolConfiguration(font: badge.font)
            let symbol = UIImage(systemName: "checkmark", withConfiguration: configuration)?
                .withTintColor(.white, renderingMode: .alwaysOriginal)
            badge.attributedText = symbol.map { NSAttributedString(attachment: NSTextAttachment(image: $0)) }
            badge.isHidden = false
        } else {
            badge.isHidden = true
        }
        progress = media.viewProgressPercentage.map { min(max($0 / 100, 0), 1) }
        track.isHidden = progress == nil
        setNeedsLayout()
    }

    private static func makeSpoilerIndicator() -> UIView {
        let font = UIFont.preferredFont(forTextStyle: .caption1)
        let symbol = UIImageView(image: UIImage(
            systemName: "eye.slash.fill",
            withConfiguration: UIImage.SymbolConfiguration(font: font, scale: .default)
                .applying(UIImage.SymbolConfiguration(weight: .semibold)),
        ))
        symbol.tintColor = .white
        symbol.sizeToFit()
        let side = max(symbol.bounds.width, symbol.bounds.height) + 14
        let surface: UIView
        if UIAccessibility.isReduceTransparencyEnabled {
            surface = UIView()
            surface.backgroundColor = UIColor.black.withAlphaComponent(0.88)
            surface.addSubview(symbol)
        } else {
            let glass = UIVisualEffectView(effect: UIGlassEffect())
            glass.contentView.addSubview(symbol)
            surface = glass
        }
        surface.frame.size = CGSize(width: side, height: side)
        surface.layer.cornerRadius = side / 2
        surface.clipsToBounds = true
        symbol.center = CGPoint(x: side / 2, y: side / 2)
        return surface
    }

    func configure(symbol: String, title: String?) {
        spoiler?.isHidden = true
        badge.isHidden = true
        leadingBadge.isHidden = true
        progress = nil
        track.isHidden = true
        show(symbol: symbol, title: title)
    }

    func showsMissingArtwork(_ kind: MediaKind?) {
        guard let kind else {
            show(symbol: nil)
            return
        }
        let name = switch kind {
        case .movie: "film.stack.fill"
        case .series: "tv.fill"
        case .season, .collection: "rectangle.stack.fill"
        case .episode, .clip: "play.rectangle.fill"
        case .playlist: "music.note.list"
        case .folder: "folder.fill"
        case .unknown: "film.fill"
        }
        show(symbol: name)
    }

    private func show(symbol: String?, title: String? = nil) {
        missingArtwork.isHidden = symbol == nil
        symbolTitle.isHidden = title == nil
        symbolTitle.text = title
        missingArtwork.tintColor = title == nil ? UIColor.white.withAlphaComponent(0.45) : symbolTitle.textColor
        setNeedsLayout()
        guard let symbol else { return }
        missingArtwork.image = UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: title == nil ? 42 : 52, weight: .semibold),
        )
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if symbolTitle.isHidden {
            missingArtwork.frame = bounds
        } else {
            let symbol = missingArtwork.image?.size ?? .zero
            let text = symbolTitle.sizeThatFits(CGSize(width: bounds.width - 16, height: bounds.height))
            let top = (bounds.height - symbol.height - 12 - text.height) / 2
            missingArtwork.frame = CGRect(x: 0, y: top, width: bounds.width, height: symbol.height)
            symbolTitle.frame = CGRect(x: 8, y: top + symbol.height + 12, width: bounds.width - 16, height: text.height)
        }
        if !badge.isHidden {
            let text = badge.intrinsicContentSize
            let height = text.height + 12
            let width = max(height, text.width + 16)
            badge.frame = CGRect(x: bounds.maxX - 8 - width, y: 8, width: width, height: height)
            badge.layer.cornerRadius = height / 2
        }
        if !leadingBadge.isHidden {
            let text = leadingBadge.intrinsicContentSize
            let height = text.height + 8
            let leading = spoiler.flatMap { $0.isHidden ? nil : $0.frame.maxX + 8 } ?? 8
            leadingBadge.frame = CGRect(x: leading, y: 8, width: text.width + 20, height: height)
            leadingBadge.layer.cornerRadius = height / 2
        }
        if let progress {
            track.frame = CGRect(x: 10, y: bounds.maxY - 14, width: bounds.width - 20, height: 4)
            fill.frame = CGRect(x: 0, y: 0, width: track.bounds.width * progress, height: 4)
        }
    }
}

private final class MediaCardCaptionView: UIView {
    private static let titleFont = UIFont.systemFont(ofSize: 24, weight: .medium)
    private static let metadataFont = UIFont.systemFont(ofSize: 20, weight: .regular)
    private static let eyebrowFont = UIFont.systemFont(ofSize: 18, weight: .semibold)
    private static let lineSpacing: CGFloat = 4
    private static let personLineSpacing: CGFloat = 2

    /// Measured from the SwiftUI cards, whose rows are this far apart whether the third line has text or not.
    private static let thirdLineRoom: CGFloat = 18

    enum Layout {
        case media
        case episode
        case person

        var height: CGFloat {
            let title = titleFont.lineHeight.rounded(.up)
            let metadata = metadataFont.lineHeight.rounded(.up)
            return switch self {
            case .media: title + lineSpacing + metadata + thirdLineRoom
            case .episode: eyebrowFont.lineHeight.rounded(.up) + lineSpacing + title
            case .person: title * 2 + personLineSpacing + metadata * 2
            }
        }
    }

    enum Line { case secondary, tertiary }

    private let title = UILabel()
    private let secondary = UILabel()
    private let tertiary = UILabel()
    private var layout = Layout.media
    private var dimmed: Line?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        title.font = Self.titleFont
        tertiary.font = Self.metadataFont
        for label in [title, secondary, tertiary] {
            label.lineBreakMode = .byTruncatingTail
            addSubview(label)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// `dimmed` is the line that shows the time left, drawn fainter than the other metadata.
    func configure(layout: Layout, title: String, secondary: String?, tertiary: String?, dimmed: Line? = nil) {
        self.layout = layout
        self.title.text = title
        if layout == .episode {
            self.secondary.attributedText = secondary.map {
                NSAttributedString(string: $0.uppercased(), attributes: [.font: Self.eyebrowFont, .kern: 1.2])
            }
        } else {
            self.secondary.attributedText = nil
            self.secondary.font = Self.metadataFont
            self.secondary.text = secondary
        }
        self.tertiary.text = tertiary
        self.dimmed = dimmed
        let lines = layout == .person ? 2 : 1
        let alignment: NSTextAlignment = layout == .person ? .center : .natural
        for label in [self.title, self.secondary] {
            label.numberOfLines = lines
            label.textAlignment = alignment
        }
        setNeedsLayout()
    }

    func setFocused(_ focused: Bool, lift: CGFloat) {
        title.textColor = UIColor(white: 1, alpha: focused ? 1 : 0.45)
        let regular: CGFloat = focused ? 0.65 : 0.32
        let faint = regular * 0.45 / 0.65
        let eyebrow: CGFloat = focused ? 0.45 : 0.32
        secondary.textColor = UIColor(
            white: 1,
            alpha: layout == .episode ? eyebrow : dimmed == .secondary ? faint : regular,
        )
        tertiary.textColor = UIColor(white: 1, alpha: dimmed == .tertiary ? faint : regular)
        transform = focused ? CGAffineTransform(translationX: 0, y: lift) : .identity
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let labels = layout == .episode ? [secondary, title, tertiary] : [title, secondary, tertiary]
        let spacing = layout == .person ? Self.personLineSpacing : Self.lineSpacing
        var top: CGFloat = 0
        for label in labels {
            let line = label.font.lineHeight.rounded(.up)
            let height = label.numberOfLines == 1
                ? line
                : min(
                    label.sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height,
                    line * 2,
                )
                .rounded(.up)
            label.frame = CGRect(x: 0, y: top, width: bounds.width, height: height)
            top += height + spacing
        }
    }
}
