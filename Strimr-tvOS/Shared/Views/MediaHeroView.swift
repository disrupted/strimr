import SwiftUI
import UIKit

struct HeroArtwork: Equatable {
    private static let colorCacheLimit = 64
    private static var colorCache: [[String]: [Color]] = [:]

    var path: String?
    /// Finds the server of the artwork.
    var owner: MediaDisplayItem

    var key: String {
        "\(owner.id)-\(path ?? "none")"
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

    func loadBackdrop(services: MediaServices?) async -> HeroBackdrop {
        guard let path, let services, let resource = await resource(services: services) else {
            return HeroBackdrop(colors: MediaBackdropGradient.colors(for: owner))
        }
        await ArtworkResourceView.preload(resource)
        let backdrop = await HeroBackdrop(resource: resource, colors: colors(services: services))
        if case let .url(url) = resource {
            Task {
                guard let data = await ArtworkSession.changedData(for: url) else { return }
                await ArtworkResourceView.replaceCachedImage(for: url, with: data)
                Self.colorCache[[services.identity.id, path]] = nil
            }
        }
        return backdrop
    }

    func cachedColors(services: MediaServices?) -> [Color]? {
        guard let path, let services else { return nil }
        return Self.colorCache[[services.identity.id, path]]
    }

    /// Sampled from the picture itself: Plex sends an episode the colours of its still, or of an older background.
    func colors(services: MediaServices?) async -> [Color] {
        if let cached = cachedColors(services: services) {
            return cached
        }
        guard let path, let services, let resource = await resource(services: services),
              let colors = try? await ImageCornerColorSampler.colors(from: resource), colors.count == 4
        else { return MediaBackdropGradient.colors(for: owner) }
        if Self.colorCache.count >= Self.colorCacheLimit {
            Self.colorCache.removeAll()
        }
        Self.colorCache[[services.identity.id, path]] = colors
        return colors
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

    init(media: MediaItem) {
        self.media = media
        fixedArtwork = nil
    }

    init(artwork: HeroArtwork, scrollFade: HeaderScrollFade? = nil) {
        media = nil
        fixedArtwork = artwork
        self.scrollFade = scrollFade
    }

    var body: some View {
        HeroBackdropView(
            key: "\(artwork?.key ?? "none")-\(settingsManager.interface.spoilerProtection.rawValue)",
            artworkOpacity: scrollFade?.artworkOpacity ?? 1,
            load: loadBackdrop,
        )
    }

    private var artwork: HeroArtwork? {
        fixedArtwork ?? media.map {
            HeroArtwork(media: $0, spoilerProtection: settingsManager.interface.spoilerProtection)
        }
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
        async let backdrop = artwork.loadBackdrop(services: services)
        // Loaded alongside the backdrop so the hero shows the logo from its first frame instead of swapping it in.
        if let media, let services, settingsManager.interface.showsTitleLogo {
            await TitleLogoView.preload(media: media, services: services, maxSize: LayoutMetrics.heroLogoMaxSize)
        }
        return await backdrop
    }
}
