import SwiftUI

/// The rows of Home as UIKit card rails.
struct HomeRails: View {
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(\.mediaCardActions) private var mediaCardActions
    @Environment(ServerRegistry.self) private var registry

    let rows: [HomeRow]
    let isLoading: Bool
    let onViewAll: (Hub) -> Void
    let onSelectMedia: (MediaDisplayItem) -> Void
    @State private var copyChoice: CopyChoice?

    var body: some View {
        CardRails(
            rails: rows.map(rail),
            isLoading: isLoading,
            snapsToRows: true,
            hidesTabBar: true,
            topFade: 48,
            insets: NSDirectionalEdgeInsets(top: 0, leading: 0, bottom: 0, trailing: LayoutMetrics.pageMargin),
            onSelect: onSelectMedia,
        )
        .taskPresentation(item: $copyChoice, style: .contextual) { choice in
            MediaSourceSelectionView(title: "media.copySelection.title", sources: choice.sources) { source in
                if let item = source.media.playableItem {
                    mediaCardActions?.play(item, false)
                }
            }
        }
    }

    private var playsContinueWatching: Bool {
        settingsManager.interface.continueWatchingAction == .play
    }

    private func rail(for row: HomeRow) -> CardRail {
        let playsOnSelect = row.kind == .continueWatching && playsContinueWatching
        return CardRail(
            id: row.id,
            title: row.title,
            subtitle: row.serverName,
            systemImage: HubIcon.systemImage(for: row),
            shape: row.style == .landscape ? .landscape : .portrait,
            items: row.items,
            offersDetails: playsOnSelect,
            isInContinueWatching: row.kind == .continueWatching,
            onViewAll: row.hub.canShowViewAll ? { onViewAll(row.hub) } : nil,
            onSelect: playsOnSelect ? { play($0, in: row) } : nil,
        )
    }

    private func play(_ media: MediaDisplayItem, in row: HomeRow) {
        guard let item = media.playableItem, let mediaCardActions else {
            onSelectMedia(media)
            return
        }
        if let copies = row.copies[item.identity], copies.count > 1 {
            copyChoice = CopyChoice(sources: sources(for: copies))
        } else {
            mediaCardActions.play(item, false)
        }
    }

    private func sources(for copies: [MediaItem]) -> [SearchResultSource] {
        MediaCopy.sorted(copies.map { item in
            MediaCopy(
                media: item,
                serverName: registry.serverName(for: item.identity.server) ?? item.identity.server.id,
                isReachable: true,
            )
        })
        .map { SearchResultSource(server: $0.server, serverName: $0.serverName, media: .playable($0.media)) }
    }
}

private struct CopyChoice: Identifiable {
    let id = UUID()
    let sources: [SearchResultSource]
}
