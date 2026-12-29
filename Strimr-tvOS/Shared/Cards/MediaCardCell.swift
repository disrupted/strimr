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

    /// A card for a moment of the playing item, such as a chapter.
    struct Still: Hashable {
        let id: String
        var title: String
        var detail: String?
        var artworkPath: String?
        var badge: String?
    }

    struct Style: Equatable {
        var shape = Shape.portrait
        var cardWidth: CGFloat
        var showsLabels = true
        var captionHeight: CGFloat?

        var artSize: CGSize {
            Self.artSize(width: cardWidth, shape: shape)
        }

        var cellHeight: CGFloat {
            guard showsLabels || shape.alwaysShowsLabels else { return artSize.height }
            return artSize.height + shape.labelSpacing + (captionHeight ?? shape.captionLayout.height)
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
        var liftsOnFocus = true
    }

    private static var placeholders: [String: UIImage] = [:]

    private let imageView = UIImageView()
    private let overlay = MediaCardOverlayView()
    private let caption = MediaCardCaptionView()
    private var shape = Shape.portrait
    private var loadTask: Task<Void, Never>?
    private var loadedKey: CardArtwork.Key?
    private var artworkImages: CardArtworkRenderer.Images?
    private(set) var media: MediaDisplayItem?
    private var context: Context?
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
        artworkImages = nil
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
        if let artworkImages {
            imageView.image = isFocused ? artworkImages.focused : artworkImages.resting
        }
        coordinator.addCoordinatedAnimations { [self] in
            caption.setFocused(isFocused, lift: focusedLift)
        }
        // Episode cards are on the page of their show already.
        if isFocused, shape != .episode {
            DetailPreparer.shared.cardFocused(media, context: self.context)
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
        artworkImages = nil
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
    func configure(media: MediaDisplayItem?, context: Context, badge: String? = nil) {
        self.media = media
        self.context = context
        let style = context.style
        setShape(style.shape)

        caption.isHidden = !style.showsLabels || media == nil
        overlay.isHidden = media == nil
        guard let media else {
            loadTask?.cancel()
            loadedKey = nil
            artworkImages = nil
            imageView.image = style.shape == .round
                ? Self.personPlaceholder(side: style.artSize.width)
                : Self.placeholder(size: style.artSize)
            accessibilityLabel = String(localized: "common.loading")
            accessibilityValue = nil
            return
        }

        let interface = context.settings?.interface
        let spoilerProtection = interface?.spoilerProtection ?? .off
        let artwork = CardArtwork(media: media, badge: badge, context: context)
        let status = artwork.key.status
        let remaining = status.progress == nil ? media.playableItem?.remainingTimeText : nil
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
        accessibilityLabel = [media.primaryLabel, secondary, tertiary, status.progress.flatMap { _ in
            media.playableItem?.remainingTimeText
        }]
        .compactMap(\.self)
        .filter { !$0.isEmpty }
        .joined(separator: ", ")
        accessibilityValue = status.progress.map { $0.formatted(.percent.precision(.fractionLength(0))) }

        load(artwork, missingArtwork: media.type)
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
        accessibilityLabel = [details.badge, details.eyebrow, title].compactMap(\.self).joined(separator: ", ")
        let artwork = CardArtwork(episode: media, details: details, context: context)
        accessibilityValue = artwork.key.status.progress.map { $0.formatted(.percent.precision(.fractionLength(0))) }
        load(artwork, missingArtwork: .episode)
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

        load(CardArtwork(path: person.thumbPath, context: context), missingArtwork: nil)
    }

    func configure(explore item: ExploreItem, context: Context) {
        media = nil
        let style = context.style
        setShape(style.shape)
        caption.isHidden = !style.showsLabels
        overlay.isHidden = false
        let year = item.year.map(String.init)
        caption.configure(layout: .media, title: item.title, secondary: year, tertiary: nil)
        caption.setFocused(isFocused, lift: focusedLift)
        let artwork = CardArtwork(explore: item, context: context)
        accessibilityLabel = [item.title, year, artwork.key.status.label].compactMap(\.self).joined(separator: ", ")
        accessibilityValue = nil
        load(artwork, missingArtwork: item.kind.mediaKind)
    }

    func configure(still: Still, context: Context) {
        media = nil
        setShape(context.style.shape)
        caption.isHidden = false
        overlay.isHidden = false
        caption.configure(layout: .media, title: still.title, secondary: still.detail, tertiary: nil)
        caption.setFocused(isFocused, lift: focusedLift)
        accessibilityValue = nil
        load(
            CardArtwork(path: still.artworkPath, status: CardArtworkStatus(label: still.badge), context: context),
            missingArtwork: .episode,
        )
    }

    func configure(artwork: CardRailArtwork, context: Context) {
        media = nil
        let style = context.style
        setShape(style.shape)
        caption.isHidden = !style.showsLabels && !style.shape.alwaysShowsLabels
        overlay.isHidden = style.shape == .round
        caption.configure(
            layout: style.shape.captionLayout, title: artwork.title, secondary: artwork.subtitle, tertiary: nil,
        )
        caption.setFocused(isFocused, lift: focusedLift)
        accessibilityLabel = [artwork.title, artwork.subtitle].compactMap(\.self).joined(separator: ", ")
        accessibilityValue = nil
        let missingArtwork: MediaKind? = switch style.shape {
        case .round: nil
        case .episode: .episode
        case .portrait, .landscape: .movie
        }
        load(CardArtwork(url: artwork.imageURL, context: context), missingArtwork: missingArtwork)
    }

    static func image(url: URL?, context: Context) async -> UIImage? {
        guard let url, let pixelSize = pixelSize(for: context)
        else { return nil }
        return await ArtworkResourceView.uiImage(for: .url(url), pixelSize: pixelSize)
    }

    static func artworkURL(of item: ExploreItem, shape: Shape) -> URL? {
        shape == .portrait ? item.posterURL : item.backdropURL ?? item.posterURL
    }

    static func label(for status: SeerrMediaStatus, isDownloading: Bool) -> String? {
        switch status {
        case .available: String(localized: "seerr.media.availability.available")
        case .partiallyAvailable: String(localized: "seerr.media.availability.partiallyAvailable")
        case .processing where isDownloading: String(localized: "seerr.media.availability.processing")
        case .processing: String(localized: "seerr.media.availability.requested")
        case .pending: String(localized: "seerr.media.availability.pending")
        case .blacklisted, .deleted: String(localized: "seerr.media.availability.unavailable")
        case .unknown: nil
        }
    }

    private func load(_ artwork: CardArtwork, missingArtwork: MediaKind?) {
        let key = artwork.key
        guard loadedKey != key else { return }
        let keepsPicture = key.hasSamePicture(as: loadedKey)
        loadedKey = key
        loadTask?.cancel()
        overlay.showsMissingArtwork(nil)
        if let images = CardArtworkLoader.cached(key) {
            show(images)
            return
        }
        if !keepsPicture {
            artworkImages = nil
            imageView.image = artwork.placeholder
        }
        loadTask = Task { [weak self] in
            guard let loaded = await CardArtworkLoader.load(artwork), let self, loadedKey == key else { return }
            if loaded.isMissing {
                overlay.showsMissingArtwork(missingArtwork)
            }
            show(loaded.images)
        }
    }

    private func show(_ images: CardArtworkRenderer.Images) {
        artworkImages = images
        imageView.image = isFocused ? images.focused : images.resting
    }

    static func pixelSize(for context: Context) -> ArtworkPixelSize? {
        context.liftsOnFocus
            ? ArtworkPixelSize(liftedSize: context.style.artSize, scale: context.scale)
            : ArtworkPixelSize(displaySize: context.style.artSize, scale: context.scale)
    }

    static func image(path: String?, context: Context) async -> UIImage? {
        guard let path, let services = context.services,
              let pixelSize = pixelSize(for: context),
              let resource = try? await services.artwork.artwork(
                  path: path,
                  width: pixelSize.width,
                  height: pixelSize.height,
              )
        else { return nil }
        return await ArtworkResourceView.uiImage(for: resource, pixelSize: pixelSize)
    }

    static func personPlaceholder(side: CGFloat) -> UIImage {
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
              let pixelSize = pixelSize(for: context)
        else { return nil }
        await model.load()
        guard let resource = model.resource else { return nil }
        return await ArtworkResourceView.uiImage(for: resource, pixelSize: pixelSize)
    }

    static func imageModel(for media: MediaDisplayItem, context: Context) -> MediaImageViewModel? {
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
    static func placeholder(size: CGSize) -> UIImage {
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
    private let missingArtwork = UIImageView()
    private let symbolTitle = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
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
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(symbol: String, title: String?) {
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
    }
}

final class MediaCardCaptionView: UIView {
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
            case .person: title + personLineSpacing + metadata
            }
        }
    }

    /// A row of media cards only keeps room for the lines one of its cards can show.
    static func mediaHeight(for items: [MediaDisplayItem], spoilerProtection: SpoilerProtectionLevel) -> CGFloat {
        let title = titleFont.lineHeight.rounded(.up)
        var hasSecondary = false
        for media in items {
            let remaining = media.playableItem?.remainingTimeText
            let isEpisode = media.playableItem?.type == .episode
            let tertiary = media.cardTertiaryLabel(
                remainingTime: isEpisode ? remaining : nil,
                spoilerProtection: spoilerProtection,
            )
            if tertiary?.isEmpty == false {
                return Layout.media.height
            }
            let secondary = media.cardSecondaryLabel(
                remainingTime: isEpisode ? nil : remaining,
                spoilerProtection: spoilerProtection,
            )
            hasSecondary = hasSecondary || secondary?.isEmpty == false
        }
        return hasSecondary ? title + lineSpacing + metadataFont.lineHeight.rounded(.up) : title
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
        let alignment: NSTextAlignment = layout == .person ? .center : .natural
        for label in [self.title, self.secondary] {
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
            let height = label.font.lineHeight.rounded(.up)
            label.frame = CGRect(x: 0, y: top, width: bounds.width, height: height)
            top += height + spacing
        }
    }
}
