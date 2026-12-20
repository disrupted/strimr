import SwiftUI

struct PlayerChapterArtworkView: View {
    @Environment(MediaServices.self) private var services: MediaServices?

    var artworkPath: String?
    var width: Int
    var height: Int

    @State private var resource: ArtworkResource?
    @State private var isLoading = false

    var body: some View {
        Group {
            if let resource {
                ArtworkResourceView(resource: resource)
            } else if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                placeholder
            }
        }
        .clipped()
        .task(id: loadID) {
            await loadArtwork()
        }
    }

    private var loadID: String {
        "\(artworkPath ?? "")|\(width)x\(height)"
    }

    private func loadArtwork() async {
        resource = nil
        guard let artworkPath, let services else {
            isLoading = false
            return
        }

        isLoading = true
        do {
            let loadedResource = try await services.artwork.artwork(
                path: artworkPath,
                width: width,
                height: height,
            )
            guard !Task.isCancelled else { return }
            resource = loadedResource
            isLoading = false
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return }
            resource = nil
            isLoading = false
        }
    }

    private var placeholder: some View {
        ZStack {
            Color.surfaceSubtle
            Image(systemName: "film")
                .font(.title2)
                .foregroundStyle(.textTertiary)
        }
    }
}
