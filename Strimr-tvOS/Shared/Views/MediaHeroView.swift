import SwiftUI
import UIKit

struct HeroArtwork: Equatable {
    var path: String?
    /// Finds the server of the artwork and the corner colours it may report.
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
        let providerColors = MediaBackdropGradient.colors(for: owner)
        guard let path,
              let services,
              let resource = try? await services.artwork.artwork(path: path, width: 3840, height: 2160)
        else {
            return HeroBackdrop(colors: providerColors)
        }

        await ArtworkResourceView.preload(resource)
        if providerColors.count == 4 {
            return HeroBackdrop(resource: resource, colors: providerColors)
        }
        let sampledColors = await (try? ImageCornerColorSampler.colors(from: resource)) ?? []
        return HeroBackdrop(resource: resource, colors: sampledColors.count == 4 ? sampledColors : [])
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
