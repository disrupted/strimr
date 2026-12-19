import SwiftUI
import UIKit

final class LiveTVCardCell: UICollectionViewCell {
    struct Content: Equatable {
        var title: String
        var subtitle: String?
        var artworkPath: String?
        var channel: LiveTVChannel?
        var status = CardArtworkStatus()
        var badgeSymbol: String?
        var placeholderSymbol: String?
        var accessibilityLabel: String
    }

    static func style(posterScale: CGFloat) -> MediaCardCell.Style {
        let width = LayoutMetrics.cardSize(for: .landscape, sizeClass: nil, posterScale: posterScale).width
        return MediaCardCell.Style(shape: .landscape, cardWidth: width.rounded())
    }

    private let imageView = UIImageView()
    private let overlay = LiveTVCardOverlayView()
    private let caption = MediaCardCaptionView()
    private var loadTask: Task<Void, Never>?
    private var loadedKey: String?
    private var artworkImages: CardArtworkRenderer.Images?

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
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let artSize = MediaCardCell.Style.artSize(width: contentView.bounds.width, shape: .landscape)
        imageView.frame = CGRect(origin: .zero, size: artSize)
        let top = artSize.height + MediaCardCell.Shape.landscape.labelSpacing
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

    private var focusedLift: CGFloat {
        let lift = (imageView.focusedFrameGuide.layoutFrame.height - imageView.bounds.height) / 2
        return lift > 0 ? lift : imageView.bounds.height * 0.06
    }

    func configure(_ content: Content, style: MediaCardCell.Style, services: MediaServices?) {
        caption.configure(layout: .media, title: content.title, secondary: content.subtitle, tertiary: nil)
        caption.setFocused(isFocused, lift: focusedLift)
        accessibilityLabel = content.accessibilityLabel
        accessibilityValue = content.status.progress.map { $0.formatted(.percent.precision(.fractionLength(0))) }
        overlay.configure(
            channel: content.channel,
            hasArtwork: content.artworkPath != nil,
            badgeSymbol: content.badgeSymbol,
            placeholderSymbol: content.placeholderSymbol,
            services: services,
        )

        let size = style.artSize
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        let key = "\(content.artworkPath ?? "")-\(size.width)x\(size.height)-\(content.status.hashValue)"
        guard loadedKey != key else { return }
        loadedKey = key
        loadTask?.cancel()
        artworkImages = nil
        let placeholder = MediaCardCell.placeholder(size: size)
        imageView.image = placeholder
        let status = content.status
        let path = content.artworkPath
        let context = MediaCardCell.Context(style: style, services: services, settings: nil, scale: scale)
        loadTask = Task { [weak self] in
            let artwork = path == nil ? nil : await MediaCardCell.image(path: path, context: context)
            var images: CardArtworkRenderer.Images?
            if !status.isEmpty {
                let base = artwork ?? placeholder
                images = await Task.detached(priority: .userInitiated) {
                    CardArtworkRenderer.images(base, size: size, scale: scale, status: status)
                }.value
            }
            guard !Task.isCancelled, let self, loadedKey == key else { return }
            artworkImages = images
            if let images {
                imageView.image = isFocused ? images.focused : images.resting
            } else if let artwork {
                imageView.image = artwork
            }
        }
    }
}

extension LiveTVCardCell.Content {
    init(item: LiveTVShelfItem, showsStartTime: Bool, now: Date) {
        let program = item.program
        var status = CardArtworkStatus()
        if let program, program.isAiring(at: now) {
            status.progress = program.progress(at: now)
            status.remaining = CardArtworkStatus.remainingText(
                duration: program.endDate.timeIntervalSince(program.startDate),
                viewOffset: now.timeIntervalSince(program.startDate),
            )
        } else if let program, showsStartTime {
            status.label = program.startDate.formatted(date: .omitted, time: .shortened)
            status.labelSymbol = "clock"
        }
        let accessibilityLabel = if let program {
            String(
                localized: "livetv.onNow.program.accessibility \(LiveTVText.title(of: program)) \(item.channel.displayTitle)",
            )
        } else {
            item.channel.displayTitle
        }
        self.init(
            title: program?.showTitle ?? item.channel.title,
            subtitle: item.channel.displayTitle,
            artworkPath: program?.artPath ?? program?.thumbPath,
            channel: item.channel,
            status: status,
            badgeSymbol: program.flatMap(LiveTVText.recordingSymbol),
            accessibilityLabel: accessibilityLabel,
        )
    }

    init(recording: DVRRecording, program: LiveTVProgram?) {
        var parts: [String] = []
        if let start = recording.startDate {
            parts.append(start.formatted(.dateTime.weekday().hour().minute()))
        }
        if let channel = recording.channelTitle {
            parts.append(channel)
        }
        let status = recording.status == .completed ? nil : String(localized: recording.status.localizedTitle)
        self.init(
            title: recording.title,
            subtitle: parts.joined(separator: " · "),
            artworkPath: program?.artPath ?? program?.thumbPath ?? recording.playableMedia?.thumbPath,
            status: CardArtworkStatus(label: status, labelSymbol: recording.status.systemImage),
            badgeSymbol: recording.status == .recording ? "record.circle.fill" : nil,
            placeholderSymbol: "record.circle",
            accessibilityLabel: [recording.title, status, parts.joined(separator: ", ")]
                .compactMap(\.self).joined(separator: ", "),
        )
    }
}

enum LiveTVText {
    static func title(of program: LiveTVProgram) -> String {
        [program.showTitle, program.episodeLabel].compactMap(\.self).joined(separator: ", ")
    }

    static func recordingSymbol(for program: LiveTVProgram) -> String? {
        guard program.isScheduledForRecording else { return nil }
        return program.isRecording ? "record.circle.fill" : "record.circle"
    }

    static func timeRange(of program: LiveTVProgram) -> String {
        program.startDate.formatted(date: .omitted, time: .shortened)
            + " – " + program.endDate.formatted(date: .omitted, time: .shortened)
    }

    static func facts(of program: LiveTVProgram?, channel: LiveTVChannel?) -> String {
        var parts: [String] = []
        if let program {
            parts.append(timeRange(of: program))
            if let episode = program.episodeLabel {
                parts.append(episode)
            }
        }
        if let channel {
            parts.append(channel.displayTitle)
        }
        return parts.joined(separator: " · ")
    }
}

private final class LiveTVCardOverlayView: UIView {
    private let logoBadge = UIView()
    private let badgeLogo = UIImageView()
    private let centerLogo = UIImageView()
    private let numberLabel = UILabel()
    private let nameLabel = UILabel()
    private lazy var nameStack = UIStackView(arrangedSubviews: [numberLabel, nameLabel])
    private let statusBadge = UIImageView()
    private let placeholder = UIImageView()
    private var logoTask: Task<Void, Never>?
    private var logoKey: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        logoBadge.backgroundColor = UIColor(Color.badgeBackground)
        logoBadge.layer.cornerRadius = 8
        logoBadge.layer.cornerCurve = .continuous
        badgeLogo.contentMode = .scaleAspectFit
        logoBadge.addSubview(badgeLogo)
        centerLogo.contentMode = .scaleAspectFit
        numberLabel.font = .monospacedDigitSystemFont(ofSize: 24, weight: .medium)
        nameLabel.font = .systemFont(ofSize: 20)
        nameLabel.numberOfLines = 2
        for label in [numberLabel, nameLabel] {
            label.textColor = UIColor(Color.textSecondary)
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
        }
        nameStack.axis = .vertical
        nameStack.alignment = .center
        nameStack.spacing = 2
        statusBadge.contentMode = .center
        statusBadge.backgroundColor = UIColor(Color.badgeBackground)
        statusBadge.tintColor = UIColor(Color.recordingIndicator)
        statusBadge.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .bold)
        placeholder.contentMode = .center
        placeholder.tintColor = UIColor.white.withAlphaComponent(0.45)
        placeholder.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 42, weight: .semibold)
        for view in [placeholder, centerLogo, nameStack, logoBadge, statusBadge] {
            addSubview(view)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        channel: LiveTVChannel?,
        hasArtwork: Bool,
        badgeSymbol: String?,
        placeholderSymbol: String?,
        services: MediaServices?,
    ) {
        let logoPath = channel?.thumbPath
        logoBadge.isHidden = !hasArtwork || logoPath == nil
        centerLogo.isHidden = hasArtwork || logoPath == nil
        nameStack.isHidden = hasArtwork || channel == nil || logoPath != nil
        numberLabel.text = channel?.number
        numberLabel.isHidden = channel?.number == nil
        nameLabel.text = channel.map { $0.callSign ?? $0.title }
        placeholder.isHidden = hasArtwork || channel != nil || placeholderSymbol == nil
        placeholder.image = placeholderSymbol.flatMap { UIImage(systemName: $0) }
        statusBadge.isHidden = badgeSymbol == nil
        statusBadge.image = badgeSymbol.flatMap { UIImage(systemName: $0) }
        loadLogo(path: logoPath, services: services)
        setNeedsLayout()
    }

    private func loadLogo(path: String?, services: MediaServices?) {
        guard path != logoKey else { return }
        logoKey = path
        logoTask?.cancel()
        badgeLogo.image = nil
        centerLogo.image = nil
        guard let path, let services else { return }
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        logoTask = Task { [weak self] in
            guard let pixelSize = ArtworkPixelSize(displaySize: CGSize(width: 320, height: 180), scale: scale),
                  let resource = try? await services.artwork.artwork(
                      path: path, width: pixelSize.width, height: pixelSize.height,
                  ),
                  let image = await ArtworkResourceView.uiImage(for: resource, pixelSize: pixelSize),
                  !Task.isCancelled, let self, logoKey == path
            else { return }
            badgeLogo.image = image
            centerLogo.image = image
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        placeholder.frame = bounds
        centerLogo.frame = bounds.insetBy(dx: bounds.height * 0.22, dy: bounds.height * 0.22)
        nameStack.frame = bounds.insetBy(dx: 16, dy: bounds.height * 0.22)
        let logoSize = CGSize(width: bounds.width * 0.22, height: bounds.height * 0.16)
        logoBadge.frame = CGRect(x: 8, y: 8, width: logoSize.width + 16, height: logoSize.height + 12)
        badgeLogo.frame = logoBadge.bounds.insetBy(dx: 8, dy: 6)
        let side: CGFloat = 36
        statusBadge.frame = CGRect(x: bounds.width - side - 8, y: 8, width: side, height: side)
        statusBadge.layer.cornerRadius = side / 2
    }
}
