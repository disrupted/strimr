import SwiftUI
import UIKit

struct HeroArtwork: Equatable {
    var path: String?
    /// The picture of the focused card, which colours the lower half next to the rows.
    var cardPath: String?
    /// Finds the server of the artwork.
    var owner: MediaDisplayItem

    var key: String {
        "\(owner.id)-\(path ?? "none")-\(cardPath ?? "none")"
    }

    init(path: String?, owner: MediaDisplayItem) {
        self.path = path
        self.owner = owner
    }

    init(media: MediaItem, spoilerProtection: SpoilerProtectionLevel) {
        self.init(
            path: MediaHeroBackgroundView.artworkPath(for: media, spoilerProtection: spoilerProtection),
            owner: .playable(media),
        )
    }

    func services(registry: ServerRegistry?, scoped: MediaServices?) -> MediaServices? {
        registry?.services(for: owner, scoped: scoped)
    }

    func preload(services: MediaServices) async {
        guard let resource = await resource(services: services) else { return }
        await ArtworkResourceView.preload(resource)
    }

    func loadBackdrop(services: MediaServices?, page: ShowPageColors?) async -> HeroBackdrop {
        guard let path, let services, let resource = await resource(services: services) else {
            return HeroBackdrop(colors: MediaBackdropGradient.colors(for: owner))
        }
        await ArtworkResourceView.preload(resource)
        if let page, page.background == nil, let background = await background(path: path, services: services) {
            page.open(with: background, services: services)
        }
        var backdrop = HeroBackdrop(resource: resource)
        if let page, let palette = page.palette {
            backdrop.colors = palette.colors
            backdrop.colorFade = page.fade
        } else {
            backdrop.colors = await colors(services: services)
        }
        if case let .url(url) = resource {
            Task {
                guard let data = await ArtworkSession.changedData(for: url) else { return }
                await ArtworkResourceView.replaceCachedImage(for: url, with: data)
                FingerprintStore.shared.forget(FingerprintStore.key(server: services.identity, path: path))
            }
        }
        return backdrop
    }

    func cachedColors(services: MediaServices?) -> [Color]? {
        guard let path, let services,
              let background = FingerprintStore.shared[FingerprintStore.key(server: services.identity, path: path)]
        else { return nil }
        guard let cardPath else { return BackdropPalette(background).colors }
        return FingerprintStore.shared[FingerprintStore.key(server: services.identity, path: cardPath)].map {
            BackdropPalette(background: background, card: $0).colors
        }
    }

    func picture(services: MediaServices?) async -> UIImage? {
        guard path != nil, let services, let resource = await resource(services: services) else { return nil }
        return await ArtworkResourceView.uiImage(for: resource)
    }

    /// With the picture of one episode, by the same rule as the page of its show.
    func colors(withEpisode stillPath: String?, services: MediaServices?) async -> [Color] {
        guard let path, let services, let background = await background(path: path, services: services)
        else { return MediaBackdropGradient.colors(for: owner) }
        var episode: ArtworkFingerprint?
        if let stillPath {
            episode = await FingerprintStore.shared.fingerprint(
                FingerprintStore.key(server: services.identity, path: stillPath),
                of: { await cardPicture(path: stillPath, services: services) },
            )
        }
        return BackdropPalette(background: background, episodes: episode).colors
    }

    /// Read from the pictures themselves: Plex sends an episode the colours of its still, or of an older background.
    func colors(services: MediaServices?) async -> [Color] {
        if let cached = cachedColors(services: services) {
            return cached
        }
        guard let path, let services, let background = await background(path: path, services: services)
        else { return MediaBackdropGradient.colors(for: owner) }
        guard let cardPath, let card = await FingerprintStore.shared.fingerprint(
            FingerprintStore.key(server: services.identity, path: cardPath),
            of: { await cardPicture(path: cardPath, services: services) },
        ) else { return BackdropPalette(background).colors }
        return BackdropPalette(background: background, card: card).colors
    }

    private func background(path: String, services: MediaServices) async -> ArtworkFingerprint? {
        await FingerprintStore.shared.fingerprint(FingerprintStore.key(server: services.identity, path: path)) {
            guard let resource = await resource(services: services) else { return nil }
            return await ArtworkResourceView.uiImage(for: resource)
        }
    }

    /// The picture the focused card shows, or the same one in a small size while the card still loads.
    private func cardPicture(path: String, services: MediaServices) async -> UIImage? {
        if let shown = CardArtworkLoader.shownImage(address: path, server: services.identity) {
            return shown
        }
        guard let resource = try? await services.artwork.artwork(path: path, width: 320, height: 320)
        else { return nil }
        return await ArtworkResourceView.uiImage(for: resource)
    }

    private func resource(services: MediaServices) async -> ArtworkResource? {
        try? await services.artwork.artwork(path: path, width: 3840, height: 2160)
    }
}

struct MediaHeroBackgroundView: View {
    @Environment(ServerRegistry.self) private var registry
    @Environment(MediaServices.self) private var scopedServices: MediaServices?
    @Environment(SettingsManager.self) private var settingsManager

    private let media: MediaItem?
    private let fixedArtwork: HeroArtwork?
    private var scrollFade: HeaderScrollFade?
    private var page: ShowPageColors?
    private var isBehindRows = false

    /// - Parameter isBehindRows: whether `media` is the focused card, which then shares its colours.
    init(media: MediaItem, page: ShowPageColors? = nil, isBehindRows: Bool = false) {
        self.media = media
        self.page = page
        self.isBehindRows = isBehindRows
        fixedArtwork = nil
    }

    init(artwork: HeroArtwork, scrollFade: HeaderScrollFade? = nil) {
        media = nil
        fixedArtwork = artwork
        self.scrollFade = scrollFade
    }

    var body: some View {
        HeroBackdropView(
            key: "\(key)-\(settingsManager.interface.spoilerProtection.rawValue)",
            artworkOpacity: scrollFade?.artworkOpacity ?? 1,
            load: loadBackdrop,
        )
    }

    /// A show's page keeps its picture while its item changes from the opened episode to the loaded show.
    private var key: String {
        guard let page, let path = artwork?.path else { return artwork?.key ?? "none" }
        return "\(FingerprintStore.stablePath(path))-\(page.changes)"
    }

    private var artwork: HeroArtwork? {
        fixedArtwork ?? media.map { media in
            var artwork = HeroArtwork(media: media, spoilerProtection: settingsManager.interface.spoilerProtection)
            if isBehindRows {
                artwork.cardPath = Self.cardPath(for: media)
            }
            return artwork
        }
    }

    /// A film in progress shows its background on the card already.
    private static func cardPath(for media: MediaItem) -> String? {
        media.type == .movie && (media.viewOffset ?? 0) > 0 ? nil : media.thumbPath
    }

    static func artworkPath(for media: MediaItem, spoilerProtection: SpoilerProtectionLevel) -> String? {
        if media.isSpoilerProtected(at: spoilerProtection) {
            return media.spoilerProtectedArtworkPath(at: spoilerProtection)
        }
        return media.grandparentArtPath
            ?? media.artPath
            ?? media.grandparentThumbPath
            ?? media.parentThumbPath
            ?? media.thumbPath
    }

    private func loadBackdrop() async -> HeroBackdrop {
        guard let artwork else { return HeroBackdrop() }
        let services = artwork.services(registry: registry, scoped: scopedServices)
        async let backdrop = artwork.loadBackdrop(services: services, page: page)
        // Loaded alongside the backdrop so the hero shows the logo from its first frame instead of swapping it in.
        if let media, let services, settingsManager.interface.showsTitleLogo {
            await TitleLogoView.preload(media: media, services: services, maxSize: LayoutMetrics.heroLogoMaxSize)
        }
        return await backdrop
    }
}
