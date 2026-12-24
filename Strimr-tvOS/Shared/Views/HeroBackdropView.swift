import SwiftUI

struct HeroBackdrop: Equatable {
    var resource: ArtworkResource?
    var colors: [Color] = []
    /// How long new colours take when the picture stays.
    var colorFade: TimeInterval = 0.7
}

extension HeroBackdrop {
    /// A picture from outside the libraries, such as TMDB's.
    static func load(url: URL?) async -> HeroBackdrop {
        guard let url else { return HeroBackdrop() }
        let resource = ArtworkResource.url(url)
        await ArtworkResourceView.preload(resource)
        let fingerprint = await FingerprintStore.shared.fingerprint(url.absoluteString) {
            await ArtworkResourceView.uiImage(for: resource)
        }
        return HeroBackdrop(resource: resource, colors: fingerprint.map { BackdropPalette($0).colors } ?? [])
    }
}

struct HeroBackdropView<Key: Equatable>: View {
    let key: Key
    var artworkOpacity: Double = 1
    let load: () async -> HeroBackdrop

    @Environment(\.layoutDirection) private var layoutDirection
    @State private var layers: [Layer] = []
    @State private var shown: HeroBackdrop?
    @State private var nextLayerID = 0
    @State private var fullAspectRatio: CGFloat = 16 / 9

    private let settleDelay: Duration = .milliseconds(100)
    private let fadeDuration: TimeInterval = 0.5

    var body: some View {
        GeometryReader { proxy in
            let screenSize = CGSize(
                width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing,
                height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom,
            )
            ZStack {
                Color(.background)
                    .ignoresSafeArea()
                    // Rounded, so the hero's slow zoom does not report a new value on every frame.
                    .onGeometryChange(for: CGFloat.self) {
                        ($0.size.width / max($0.size.height, 1) * 100).rounded() / 100
                    } action: {
                        fullAspectRatio = $0
                    }

                ForEach(layers) { layer in
                    layerView(layer, screenSize: screenSize)
                        // Faded as one image: on its own, a half faded cover lets the artwork's edges through.
                        .compositingGroup()
                        .transition(.opacity)
                }
            }
        }
        .task(id: key) {
            await update()
        }
    }

    private func layerView(_ layer: Layer, screenSize: CGSize) -> some View {
        ZStack {
            // The frame is taller while the home showcases a slide: filling it zooms the artwork between the two.
            Group {
                if let artwork = layer.artwork {
                    Image(uiImage: artwork)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color.surfaceSubtle
                }
            }
            .frame(
                width: screenSize.width * HeroBackdropRenderer.artworkShare,
                height: screenSize.height * HeroBackdropRenderer.artworkShare,
            )
            .clipped()
            .opacity(artworkOpacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .ignoresSafeArea()

            Image(uiImage: layer.cover)
                .resizable()
                .ignoresSafeArea()
        }
        .accessibilityHidden(true)
    }

    /// The new backdrop is only committed once its artwork and colors are ready, then fades in over the
    /// previous one, which stays opaque underneath so the crossfade never dips to the plain background.
    /// The settle delay skips loading every item crossed during a fast focus scroll.
    private func update() async {
        if !layers.isEmpty {
            try? await Task.sleep(for: settleDelay)
            guard !Task.isCancelled else { return }
        }

        let backdrop = await load()
        guard !Task.isCancelled else { return }
        let keepsPicture = !layers.isEmpty && backdrop.resource == shown?.resource
        guard !keepsPicture || backdrop.colors != shown?.colors else { return }
        // Nothing else on screen changes along with the colours alone, so they take longer.
        let duration = keepsPicture ? backdrop.colorFade : fadeDuration

        let layer = await render(backdrop)
        guard !Task.isCancelled else { return }
        nextLayerID += 1
        shown = backdrop
        withAnimation(.easeInOut(duration: duration)) {
            layers.append(layer)
        }

        try? await Task.sleep(for: .seconds(duration))
        guard !Task.isCancelled else { return }
        layers.removeAll { $0.id != layer.id }
    }

    private func render(_ backdrop: HeroBackdrop) async -> Layer {
        async let cover = HeroBackdropRenderer.cover(
            glowColors: backdrop.colors.count == 4 ? backdrop.colors.map { UIColor($0) } : nil,
            background: UIColor(resource: .background),
            aspectRatio: fullAspectRatio,
            isRightToLeft: layoutDirection == .rightToLeft,
        )
        let artwork: UIImage? = if let resource = backdrop.resource {
            await ArtworkResourceView.uiImage(for: resource)
        } else {
            nil
        }
        return await Layer(id: nextLayerID, artwork: artwork, cover: cover)
    }

    private struct Layer: Identifiable {
        let id: Int
        let artwork: UIImage?
        let cover: UIImage
    }
}
