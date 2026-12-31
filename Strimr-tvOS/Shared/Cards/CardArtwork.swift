import UIKit

/// The finished image of a card, badges included. A card and its preload describe it the same way and share the result.
struct CardArtwork {
    nonisolated struct Key: Hashable {
        var server: ServerIdentity?
        var address: String?
        var pixelSize: ArtworkPixelSize?
        var isRound: Bool
        var status: CardArtworkStatus
        var isFocused = false

        /// Whether only the badges differ, so the shown card can stay until the new one is ready.
        func hasSamePicture(as other: Key?) -> Bool {
            guard var other else { return false }
            other.status = status
            return other == self
        }
    }

    let key: Key
    private let context: MediaCardCell.Context
    private let fetch: (_ isFocused: Bool) async -> UIImage?

    private init(
        address: String?,
        status: CardArtworkStatus,
        context: MediaCardCell.Context,
        isFocused: Bool = false,
        fetch: @escaping (_ isFocused: Bool) async -> UIImage?,
    ) {
        key = Key(
            server: context.services?.identity,
            address: address,
            pixelSize: MediaCardCell.pixelSize(for: context, isFocused: isFocused),
            isRound: context.style.shape == .round,
            status: status,
            isFocused: isFocused,
        )
        self.context = context
        self.fetch = fetch
    }

    /// The same card for its focused size, or nil when one image serves both.
    var focused: CardArtwork? {
        guard context.hasFocusedArtwork else { return nil }
        return CardArtwork(address: key.address, status: key.status, context: context, isFocused: true, fetch: fetch)
    }

    init(path: String?, status: CardArtworkStatus = CardArtworkStatus(), context: MediaCardCell.Context) {
        self.init(address: path, status: status, context: context) {
            await MediaCardCell.image(path: path, context: context, isFocused: $0)
        }
    }

    init(url: URL?, status: CardArtworkStatus = CardArtworkStatus(), context: MediaCardCell.Context) {
        self.init(address: url?.absoluteString, status: status, context: context) {
            await MediaCardCell.image(url: url, context: context, isFocused: $0)
        }
    }

    init(explore item: ExploreItem, context: MediaCardCell.Context) {
        self.init(
            url: MediaCardCell.artworkURL(of: item, shape: context.style.shape),
            status: CardArtworkStatus(label: item.seerrStatus.flatMap {
                MediaCardCell.label(for: $0, isDownloading: item.seerrMedia?.mediaInfo?.isDownloading ?? false)
            }),
            context: context,
        )
    }

    init(media: MediaDisplayItem, badge: String? = nil, context: MediaCardCell.Context) {
        let model = MediaCardCell.imageModel(for: media, context: context)
        let showsBadges = context.settings?.interface.showsWatchStatusBadges ?? true
        let item = media.playableItem
        let status = CardArtworkStatus(
            progress: badge == nil ? Self.progress(of: media) : nil,
            remaining: CardArtworkStatus.remainingText(duration: item?.duration, viewOffset: item?.viewOffset),
            label: badge,
            watched: showsBadges && media.isFullyWatched,
            unwatchedCount: showsBadges ? media.remainingUnwatchedLeaves : nil,
            hidesSpoiler: model?.hidesSpoiler ?? false,
        )
        self.init(address: model?.artworkPath, status: status, context: context) {
            await MediaCardCell.image(for: media, context: context, isFocused: $0)
        }
    }

    init(episode media: MediaDisplayItem, details: MediaCardCell.EpisodeDetails, context: MediaCardCell.Context) {
        let interface = context.settings?.interface
        let episode = media.playableItem
        let progress = Self.progress(of: media)
        self.init(
            path: details.artworkPath,
            status: CardArtworkStatus(
                progress: progress,
                remaining: CardArtworkStatus.remainingText(
                    duration: episode?.duration,
                    viewOffset: episode?.viewOffset,
                ),
                label: progress == nil ? details.badge : nil,
                watched: (interface?.showsWatchStatusBadges ?? true) && media.isFullyWatched,
                hidesSpoiler: episode?.isSpoilerProtected(at: interface?.spoilerProtection ?? .off) ?? false,
            ),
            context: context,
        )
    }

    private static func progress(of media: MediaDisplayItem) -> Double? {
        media.viewProgressPercentage.map { min(max($0 / 100, 0), 1) }
    }

    var placeholder: UIImage {
        key.isRound
            ? MediaCardCell.personPlaceholder(side: context.style.artSize.width)
            : MediaCardCell.placeholder(size: context.style.artSize)
    }

    var rowImages: (resting: UIImage, focused: UIImage)? {
        CardArtworkRenderer.row(status: key.status, size: context.style.artSize, scale: context.scale)
    }

    fileprivate func render() async -> CardArtworkLoader.Artwork {
        let artwork = await fetch(key.isFocused)
        let base = artwork ?? placeholder
        let (size, scale, key) = (context.style.artSize, context.scale, key)
        let image = await Task.detached(priority: .userInitiated) {
            if key.isRound {
                return artwork.map { CardArtworkRenderer.circular($0, side: size.width, scale: scale) } ?? base
            }
            return key.status.isEmpty ? base : CardArtworkRenderer.image(
                base, size: size, scale: scale, status: key.status, isFocused: key.isFocused,
            )
        }.value
        return CardArtworkLoader.Artwork(image: image, isMissing: artwork == nil)
    }
}

enum CardArtworkLoader {
    struct Artwork {
        let image: UIImage
        let isMissing: Bool
    }

    private final class Load {
        let task: Task<Artwork, Never>
        var waiters = 0

        init(task: Task<Artwork, Never>) {
            self.task = task
        }
    }

    private static let resting = cache(megabytes: 192)
    /// Only the focused card and its neighbours need theirs.
    private static let focused = cache(megabytes: 32)

    private static func cache(megabytes: Int) -> NSCache<CacheKey, UIImage> {
        let cache = NSCache<CacheKey, UIImage>()
        cache.totalCostLimit = megabytes * 1024 * 1024
        return cache
    }

    private static func cache(for key: CardArtwork.Key) -> NSCache<CacheKey, UIImage> {
        key.isFocused ? focused : resting
    }

    private static var loads: [CardArtwork.Key: Load] = [:]
    /// The last finished card per picture, in whatever size and with whatever badges.
    private static var lastKeys: [String: CardArtwork.Key] = [:]

    static func shownImage(address: String, server: ServerIdentity) -> UIImage? {
        guard let key = lastKeys[address], key.server == server else { return nil }
        return cached(key)
    }

    static func cached(_ key: CardArtwork.Key) -> UIImage? {
        cache(for: key).object(forKey: CacheKey(key))
    }

    static func remove(_ key: CardArtwork.Key) {
        cache(for: key).removeObject(forKey: CacheKey(key))
    }

    /// Nil once the caller is cancelled. The work itself only stops when nobody waits for it any more.
    static func load(_ artwork: CardArtwork) async -> Artwork? {
        if let image = cached(artwork.key) {
            return Artwork(image: image, isMissing: false)
        }
        let load = loads[artwork.key] ?? start(artwork)
        load.waiters += 1
        let result = await withTaskCancellationHandler {
            await load.task.value
        } onCancel: {
            Task { @MainActor in leave(load, key: artwork.key) }
        }
        return Task.isCancelled ? nil : result
    }

    private static func start(_ artwork: CardArtwork) -> Load {
        let load = Load(task: Task {
            let result = await artwork.render()
            guard !Task.isCancelled else { return result }
            loads[artwork.key] = nil
            if !result.isMissing {
                cache(for: artwork.key).setObject(result.image, forKey: CacheKey(artwork.key), cost: result.image.cost)
                if !artwork.key.isFocused, let address = artwork.key.address {
                    lastKeys[address] = artwork.key
                }
            }
            return result
        })
        loads[artwork.key] = load
        return load
    }

    private static func leave(_ load: Load, key: CardArtwork.Key) {
        load.waiters -= 1
        guard load.waiters == 0, loads[key] === load else { return }
        loads[key] = nil
        load.task.cancel()
    }
}

private final nonisolated class CacheKey: NSObject {
    private let key: CardArtwork.Key

    init(_ key: CardArtwork.Key) {
        self.key = key
    }

    override var hash: Int {
        key.hashValue
    }

    override func isEqual(_ object: Any?) -> Bool {
        (object as? CacheKey)?.key == key
    }
}

private extension UIImage {
    var cost: Int {
        cgImage.map { $0.bytesPerRow * $0.height } ?? 0
    }
}

/// Keeps the preloads of one screen, so they can be cancelled when it moves on.
final class CardArtworkPreloader {
    private static let linesAhead = 4

    private var tasks: [CardArtwork.Key: Task<Void, Never>] = [:]
    private var lastLine: Int?

    isolated deinit {
        tasks.values.forEach { $0.cancel() }
    }

    func preload(_ artworks: [CardArtwork]) {
        for artwork in artworks where tasks[artwork.key] == nil && CardArtworkLoader.cached(artwork.key) == nil {
            tasks[artwork.key] = Task { [weak self] in
                _ = await CardArtworkLoader.load(artwork)
                guard !Task.isCancelled else { return }
                self?.tasks[artwork.key] = nil
            }
        }
    }

    /// Preloads the next lines of a grid when a card appears. The system asks for almost none during fast scrolling.
    func readAhead(from index: Int, columns: Int, artwork: (Int) -> CardArtwork?) {
        let line = index / max(columns, 1)
        guard line != lastLine else { return }
        let isForward = line >= lastLine ?? 0
        lastLine = line
        let lines = isForward ? line + 1 ... line + Self.linesAhead : max(line - Self.linesAhead, 0) ... line
        let cards = lines.lowerBound * columns ..< (lines.upperBound + 1) * columns
        let window = cards.compactMap(artwork)
        let keys = Set(window.map(\.key))
        for (key, task) in tasks where !keys.contains(key) {
            task.cancel()
            tasks[key] = nil
        }
        preload(isForward ? window : window.reversed())
    }

    func cancel(_ artworks: [CardArtwork]) {
        for artwork in artworks {
            tasks.removeValue(forKey: artwork.key)?.cancel()
        }
    }
}
