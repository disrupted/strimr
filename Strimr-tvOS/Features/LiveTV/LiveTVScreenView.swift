import SwiftUI

struct LiveTVScreenView: View {
    let store: LiveTVStore
    let onPlayLive: (LiveTVLaunchContext) -> Void
    let onPlayRecording: (MediaItem) -> Void
    let onOpenLibrary: (String) -> Void

    @State private var isManagingFavorites = false

    var body: some View {
        LiveTVScreen(
            store: store,
            model: LiveTVController.Model(
                onPlayLive: onPlayLive,
                onPlayRecording: onPlayRecording,
                onOpenLibrary: onOpenLibrary,
                onManageFavorites: { isManagingFavorites = true },
            ),
        )
        .ignoresSafeArea()
        .taskPresentation(isPresented: $isManagingFavorites) {
            FavoriteChannelOrderView(store: store)
        }
    }
}

private struct LiveTVScreen: UIViewControllerRepresentable {
    let store: LiveTVStore
    let model: LiveTVController.Model

    func makeUIViewController(context _: Context) -> LiveTVController {
        LiveTVController(store: store)
    }

    func updateUIViewController(_ controller: LiveTVController, context: Context) {
        var model = model
        model.environment = context.environment
        controller.model = model
    }
}
