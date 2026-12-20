import SwiftUI

/// Shown when the displayed copy's server is offline and another copy is reachable: plays that copy instead.
struct ReachableCopyPlayButton: View {
    @Environment(ServerRegistry.self) private var registry
    let viewModel: MediaDetailViewModel
    let presenter: any PlaybackPresenting

    var body: some View {
        if let copy = viewModel.reachableCopyReplacingUnavailableServer,
           let services = registry.services(for: copy.server)
        {
            Button {
                Task {
                    await PlaybackLauncher(services: services, coordinator: presenter)
                        .play(ratingKey: copy.media.id, type: copy.media.type)
                }
            } label: {
                Label(String(localized: "media.availableOn.play \(copy.serverName)"), systemImage: "play.fill")
            }
            .actionButtonStyle(.primary)
        }
    }
}
