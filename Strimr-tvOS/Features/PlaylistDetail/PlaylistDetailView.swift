import Observation
import SwiftUI

struct PlaylistDetailView: View {
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State var viewModel: PlaylistDetailViewModel
    @State private var backdropFade = HeaderScrollFade()
    @State private var isRenaming = false
    @State private var isConfirmingDeletion = false
    let onSelectMedia: (MediaDisplayItem) -> Void
    let onPlay: (String) -> Void
    let onShuffle: (String) -> Void
    let onPlayEntry: (PlaylistEntry) -> Void

    init(
        viewModel: PlaylistDetailViewModel,
        onSelectMedia: @escaping (MediaDisplayItem) -> Void = { _ in },
        onPlay: @escaping (String) -> Void = { _ in },
        onShuffle: @escaping (String) -> Void = { _ in },
        onPlayEntry: @escaping (PlaylistEntry) -> Void = { _ in },
    ) {
        _viewModel = State(initialValue: viewModel)
        self.onSelectMedia = onSelectMedia
        self.onPlay = onPlay
        self.onShuffle = onShuffle
        self.onPlayEntry = onPlayEntry
    }

    var body: some View {
        @Bindable var bindableViewModel = viewModel

        ZStack(alignment: .topLeading) {
            if let artwork = viewModel.heroArtwork(spoilerProtection: settingsManager.interface.spoilerProtection) {
                MediaHeroBackgroundView(artwork: artwork, scrollFade: backdropFade)
            }

            PlaylistScreen(viewModel: viewModel, makeActions: actions)
                .ignoresSafeArea()
        }
        .toolbar(.hidden, for: .tabBar)
        .playlistNamePrompt(
            isPresented: $isRenaming,
            title: "playlist.rename.title",
            confirmTitle: "playlist.rename.action",
            initialName: viewModel.playlist.title,
        ) { title in
            Task { await viewModel.rename(to: title) }
        }
        .playlistDeleteConfirmation(isPresented: $isConfirmingDeletion, playlistTitle: viewModel.playlist.title) {
            Task {
                if await viewModel.delete() {
                    dismiss()
                }
            }
        }
        .playlistActionFailureAlert($bindableViewModel.actionFailure)
        .task {
            await viewModel.load()
        }
        .onAppear {
            Task { await viewModel.refreshIfNeeded() }
        }
        .onChange(of: scenePhase) { _, newValue in
            guard newValue == .active else { return }
            Task { await viewModel.refreshIfNeeded() }
        }
    }

    private func actions(_ environment: EnvironmentValues) -> PlaylistScreenActions {
        let id = viewModel.playlist.id
        return PlaylistScreenActions(
            environment: environment,
            onPlay: { onPlay(id) },
            onShuffle: { onShuffle(id) },
            onPlayEntry: onPlayEntry,
            onSelectMedia: onSelectMedia,
            onRename: { isRenaming = true },
            onDelete: { isConfirmingDeletion = true },
            onHeaderScroll: backdropFade.update,
        )
    }
}

private struct PlaylistScreen: UIViewControllerRepresentable {
    let viewModel: PlaylistDetailViewModel
    let makeActions: (EnvironmentValues) -> PlaylistScreenActions

    func makeUIViewController(context _: Context) -> PlaylistController {
        PlaylistController(viewModel: viewModel)
    }

    func updateUIViewController(_ controller: PlaylistController, context: Context) {
        controller.actions = makeActions(context.environment)
    }
}
