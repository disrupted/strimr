import UIKit

/// The artwork of a card: the exact resting size, replaced by one made for the focused size while the card has focus.
final class CardArtworkView: UIImageView {
    /// For cards whose status changes every minute, as their old images would fill the cache.
    var dropsOutdatedImages = false

    /// Apart from the picture, as only then its brightness can change along with the system's focus animation.
    private let row = UIImageView()
    private var rowImages: (resting: UIImage, focused: UIImage)?
    private var artwork: CardArtwork?
    private var resting: UIImage?
    private var loadTask: Task<Void, Never>?
    private var focusTask: Task<Void, Never>?
    private var focusChanges = 0
    private var isAnimatingFocus = false

    init() {
        super.init(frame: .zero)
        adjustsImageWhenAncestorFocused = true
        contentMode = .scaleAspectFill
        row.contentMode = .bottomLeft
        row.frame = overlayContentView.bounds
        row.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlayContentView.addSubview(row)
        updateRow()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func reset() {
        loadTask?.cancel()
        focusTask?.cancel()
        artwork = nil
        resting = nil
        row.image = nil
    }

    func show(placeholder: UIImage) {
        reset()
        image = placeholder
    }

    func show(_ artwork: CardArtwork, setMissing: @escaping (Bool) -> Void = { _ in }) {
        let key = artwork.key
        let previousKey = self.artwork?.key
        guard key != previousKey else { return }
        loadTask?.cancel()
        focusTask?.cancel()
        self.artwork = artwork
        setMissing(false)
        let outdatedKey = key.hasSamePicture(as: previousKey) ? previousKey : nil
        if let image = CardArtworkLoader.cached(key) {
            show(resting: image, replacing: outdatedKey)
            return
        }
        if outdatedKey == nil {
            resting = nil
            row.image = nil
            image = artwork.placeholder
        }
        loadTask = Task { [weak self] in
            guard let loaded = await CardArtworkLoader.load(artwork), let self, self.artwork?.key == key else { return }
            setMissing(loaded.isMissing)
            show(resting: loaded.image, replacing: outdatedKey)
        }
    }

    private func show(resting image: UIImage, replacing outdatedKey: CardArtwork.Key?) {
        resting = image
        if !isCardFocused || outdatedKey == nil {
            self.image = image
        }
        rowImages = artwork?.rowImages
        showRowImage()
        updateRow()
        updateImage()
        if isCardFocused {
            loadFocusedImage()
        }
        if dropsOutdatedImages, let outdatedKey {
            CardArtworkLoader.remove(outdatedKey)
        }
    }

    // MARK: Focus

    /// The cell calls this, as a view isn't told about the focus of its ancestors.
    func cardFocusChanged(with coordinator: UIFocusAnimationCoordinator) {
        focusTask?.cancel()
        focusChanges += 1
        let change = focusChanges
        isAnimatingFocus = true
        showRowImage()
        if isCardFocused {
            loadFocusedImage()
        }
        coordinator.addCoordinatedAnimations { [weak self] in
            self?.updateRow()
        } completion: { [weak self] in
            guard let self, change == focusChanges else { return }
            isAnimatingFocus = false
            updateImage()
        }
    }

    /// Changes as the card starts to move, where it can't be seen.
    private func showRowImage() {
        guard resting != nil else { return }
        row.image = isCardFocused ? rowImages?.focused : rowImages?.resting
    }

    /// tvOS holds overlays closer to the viewer than the focused picture, which enlarges them by about 2 % more.
    private func updateRow() {
        row.alpha = isCardFocused ? 1 : 0.75
        row.transform = isCardFocused ? CGAffineTransform(scaleX: 0.979, y: 0.979) : .identity
    }

    private var isCardFocused: Bool {
        guard let focused = window?.windowScene?.focusSystem?.focusedItem as? UIView else { return false }
        return isDescendant(of: focused)
    }

    /// A new image ends the system's focus animation at once, so it waits for the end of it.
    private func updateImage() {
        guard !isAnimatingFocus, let resting else { return }
        if isCardFocused, let focused = artwork?.focused {
            if let ready = CardArtworkLoader.cached(focused.key) {
                image = ready
            }
        } else {
            image = resting
        }
    }

    private func loadFocusedImage() {
        focusTask?.cancel()
        guard resting != nil, let focused = artwork?.focused else { return }
        focusTask = Task { [weak self] in
            guard await CardArtworkLoader.load(focused) != nil else { return }
            self?.updateImage()
            await self?.prepareNeighbours()
        }
    }

    /// Twice, as the scrolling that follows a move brings in the next cards.
    private func prepareNeighbours() async {
        for delay in [Duration.zero, .milliseconds(350)] {
            try? await Task.sleep(for: delay)
            for artwork in neighbours() {
                guard !Task.isCancelled else { return }
                _ = await CardArtworkLoader.load(artwork)
            }
        }
    }

    /// The focused images of the cards beside this one and in the rows above and below.
    private func neighbours() -> [CardArtwork] {
        let ancestors = sequence(first: self as UIView, next: \.superview)
        guard let list = ancestors.compactMap({ $0 as? UICollectionView }).last else { return [] }
        let area = convert(bounds, to: list).insetBy(dx: -bounds.width / 2, dy: -200)
        return Self.artworkViews(in: list)
            .filter { $0 !== self && $0.convert($0.bounds, to: list).intersects(area) }
            .compactMap { $0.artwork?.focused }
    }

    private static func artworkViews(in list: UICollectionView) -> [CardArtworkView] {
        list.visibleCells.flatMap(\.contentView.subviews).flatMap { view in
            if let list = view as? UICollectionView {
                return artworkViews(in: list)
            }
            return [view as? CardArtworkView].compactMap(\.self)
        }
    }
}
