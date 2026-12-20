import SwiftUI
import UIKit

struct MediaHeroBackgroundView: View {
    @Environment(ServerRegistry.self) private var registry
    @Environment(MediaServices.self) private var scopedServices: MediaServices?
    @Environment(SettingsManager.self) private var settingsManager

    let media: MediaItem

    var body: some View {
        HeroBackdropView(
            key: "\(media.id)-\(artworkPath ?? "none")-\(settingsManager.interface.spoilerProtection.rawValue)",
            load: loadBackdrop,
        )
    }

    private var artworkPath: String? {
        Self.artworkPath(for: media, spoilerProtection: settingsManager.interface.spoilerProtection)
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
        let services = registry.services(for: .playable(media), scoped: scopedServices)
        async let backdrop = loadBackdropImage(services: services)
        // Loaded alongside the backdrop so the hero shows the logo from its first frame instead of swapping it in.
        if let services, settingsManager.interface.showsTitleLogo {
            await TitleLogoView.preload(media: media, services: services, maxSize: LayoutMetrics.heroLogoMaxSize)
        }
        return await backdrop
    }

    private func loadBackdropImage(services: MediaServices?) async -> HeroBackdrop {
        let providerColors = MediaBackdropGradient.colors(for: .playable(media))
        guard let path = artworkPath,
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
