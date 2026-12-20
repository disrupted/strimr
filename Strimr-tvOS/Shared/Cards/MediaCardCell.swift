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
    }

    private static var placeholders: [String: UIImage] = [:]

    private let imageView = UIImageView()
    private let overlay = MediaCardOverlayView()
    private let caption = MediaCardCaptionView()
    private var shape = Shape.portrait
    private var loadTask: Task<Void, Never>?
    private var loadedKey: String?
    private var artworkImages: CardArtworkRenderer.Images?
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
        let hidesSpoiler = Self.imageModel(for: media, context: context).map { model in
            model.hidesSpoiler(
                at: model.spoilerProtection,
                landscape: model.landscapeEpisodeArtwork,
                portrait: model.portraitEpisodeArtwork,
            )
        } ?? false
        let showsBadges = interface?.showsWatchStatusBadges ?? true
        let progress = badge == nil ? Self.progress(of: media) : nil
        let status = CardArtworkStatus(
            progress: progress,
            remaining: CardArtworkStatus.remainingText(
                duration: media.playableItem?.duration,
                viewOffset: media.playableItem?.viewOffset,
            ),
            label: badge,
            watched: showsBadges && media.isFullyWatched,
            unwatchedCount: showsBadges ? media.remainingUnwatchedLeaves : nil,
            hidesSpoiler: hidesSpoiler,
        )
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

        load(
            key: "\(media.id)-\(style.artSize.width)x\(style.artSize.height)",
            status: status,
            context: context,
            missingArtwork: media.type,
        ) {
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
        let progress = Self.progress(of: media)
        let status = CardArtworkStatus(
            progress: progress,
            remaining: CardArtworkStatus.remainingText(duration: episode?.duration, viewOffset: episode?.viewOffset),
            label: progress == nil ? details.badge : nil,
            watched: (interface?.showsWatchStatusBadges ?? true) && media.isFullyWatched,
            hidesSpoiler: episode?.isSpoilerProtected(at: spoilerProtection) ?? false,
        )
        accessibilityLabel = [details.badge, details.eyebrow, title].compactMap(\.self).joined(separator: ", ")
        accessibilityValue = progress.map { $0.formatted(.percent.precision(.fractionLength(0))) }

        let path = details.artworkPath
        load(key: "\(media.id)-\(path ?? "")", status: status, context: context, missingArtwork: .episode) {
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

    func configure(explore item: ExploreItem, context: Context) {
        media = nil
        let style = context.style
        setShape(style.shape)
        caption.isHidden = !style.showsLabels
        overlay.isHidden = false
        let year = item.year.map(String.init)
        caption.configure(layout: .media, title: item.title, secondary: year, tertiary: nil)
        caption.setFocused(isFocused, lift: focusedLift)
        let status = CardArtworkStatus(label: item.seerrStatus.flatMap {
            Self.label(for: $0, isDownloading: item.seerrMedia?.mediaInfo?.isDownloading ?? false)
        })
        accessibilityLabel = [item.title, year, status.label].compactMap(\.self).joined(separator: ", ")
        accessibilityValue = nil
        let url = Self.artworkURL(of: item, shape: style.shape)
        load(
            key: "explore-\(item.id)-\(url?.absoluteString ?? "")-\(style.artSize.width)x\(style.artSize.height)",
            status: status,
            context: context,
            missingArtwork: item.kind.mediaKind,
        ) {
            await Self.image(explore: item, context: context)
        }
    }

    func configure(still: Still, context: Context) {
        media = nil
        setShape(context.style.shape)
        caption.isHidden = false
        overlay.isHidden = false
        caption.configure(layout: .media, title: still.title, secondary: still.detail, tertiary: nil)
        caption.setFocused(isFocused, lift: focusedLift)
        accessibilityValue = nil
        let path = still.artworkPath
        load(
            key: "still-\(still.id)-\(path ?? "")-\(context.style.artSize.width)",
            status: CardArtworkStatus(label: still.badge),
            context: context,
            missingArtwork: .episode,
        ) {
            await Self.image(path: path, context: context)
        }
    }

    static func image(explore item: ExploreItem, context: Context) async -> UIImage? {
        await image(url: artworkURL(of: item, shape: context.style.shape), context: context)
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
        let url = artwork.imageURL
        let key = "artwork-\(artwork.id)-\(url?.absoluteString ?? "")-\(style.artSize.width)x\(style.artSize.height)"
        guard style.shape == .round else {
            load(
                key: key,
                status: CardArtworkStatus(),
                context: context,
                missingArtwork: style.shape == .episode ? .episode : .movie,
            ) {
                await Self.image(url: url, context: context)
            }
            return
        }
        let side = style.artSize.width
        load(key: key, placeholder: Self.personPlaceholder(side: side), missingArtwork: nil) {
            await Self.image(url: url, context: context).map { Self.circular($0, side: side) }
        }
    }

    static func image(url: URL?, context: Context) async -> UIImage? {
        guard let url, let pixelSize = ArtworkPixelSize(displaySize: context.style.artSize, scale: context.scale)
        else { return nil }
        return await ArtworkResourceView.uiImage(for: .url(url), pixelSize: pixelSize)
    }

    private static func artworkURL(of item: ExploreItem, shape: Shape) -> URL? {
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

    private static func progress(of media: MediaDisplayItem) -> Double? {
        media.viewProgressPercentage.map { min(max($0 / 100, 0), 1) }
    }

    private func load(
        key: String,
        status: CardArtworkStatus,
        context: Context,
        missingArtwork: MediaKind,
        image: @escaping () async -> UIImage?,
    ) {
        load(
            key: status.isEmpty ? key : "\(key)-\(status.hashValue)",
            placeholder: Self.placeholder(size: context.style.artSize),
            missingArtwork: missingArtwork,
            status: status.isEmpty ? nil : (status, context.style.artSize, context.scale),
            image: image,
        )
    }

    private func load(
        key: String,
        placeholder: UIImage,
        missingArtwork: MediaKind?,
        status: (CardArtworkStatus, size: CGSize, scale: CGFloat)? = nil,
        image: @escaping () async -> UIImage?,
    ) {
        guard loadedKey != key else { return }
        loadedKey = key
        loadTask?.cancel()
        artworkImages = nil
        imageView.image = placeholder
        overlay.showsMissingArtwork(nil)
        loadTask = Task { [weak self] in
            let artwork = await image()
            var images: CardArtworkRenderer.Images?
            if let (status, size, scale) = status {
                let base = artwork ?? placeholder
                images = await Task.detached(priority: .userInitiated) {
                    CardArtworkRenderer.images(base, size: size, scale: scale, status: status)
                }.value
            }
            guard !Task.isCancelled, let self, loadedKey == key else { return }
            if artwork == nil {
                overlay.showsMissingArtwork(missingArtwork)
            }
            artworkImages = images
            if let images {
                imageView.image = isFocused ? images.focused : images.resting
            } else if let artwork {
                imageView.image = artwork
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
            case .person: title * 2 + personLineSpacing + metadata * 2
            }
        }
    }

    /// The captions of a row of people only take the lines its longest name and role need.
    static func personHeight(for people: [CastMember], width: CGFloat) -> CGFloat {
        let title = titleFont.lineHeight.rounded(.up)
        let metadata = metadataFont.lineHeight.rounded(.up)
        func lines(_ text: String, _ font: UIFont) -> CGFloat {
            let height = (text as NSString).boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude),
                options: .usesLineFragmentOrigin,
                attributes: [.font: font],
                context: nil,
            ).height
            return min(2, max(1, (height / font.lineHeight).rounded()))
        }
        let nameLines = people.map { lines($0.name, titleFont) }.max() ?? 1
        let roles = people.compactMap(\.character).filter { !$0.isEmpty }
        let roleLines = people.isEmpty ? 1 : roles.map { lines($0, metadataFont) }.max() ?? 0
        let roleHeight = roleLines > 0 ? personLineSpacing + metadata * roleLines : 0
        return title * nameLines + roleHeight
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
