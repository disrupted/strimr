import SwiftUI

struct LibraryRecommendedView: View {
    @Environment(SettingsManager.self) private var settingsManager
    @Environment(\.scenePhase) private var scenePhase
    @Environment(MediaFocusModel.self) private var focusModel
    @EnvironmentObject private var coordinator: MainCoordinator

    @State var viewModel: LibraryRecommendedViewModel
    @Binding var heroMedia: MediaItem?
    let onSelectMedia: (MediaDisplayItem) -> Void
    private let focusOverflowInset: CGFloat = 24

    private let landscapeHubIdentifiers: [String] = [
        "inprogress",
        "nextup",
    ]

    init(
        viewModel: LibraryRecommendedViewModel,
        heroMedia: Binding<MediaItem?>,
        onSelectMedia: @escaping (MediaDisplayItem) -> Void = { _ in },
    ) {
        _viewModel = State(initialValue: viewModel)
        _heroMedia = heroMedia
        self.onSelectMedia = onSelectMedia
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                if let heroMedia {
                    MediaHeroContentView(media: heroMedia, fitsSummaryToHeight: true)
                        .frame(
                            maxWidth: proxy.size.width * 0.60,
                            maxHeight: rowsTop(in: proxy) - LayoutMetrics.heroRowsGap,
                            alignment: .topLeading,
                        )
                        .padding(.leading, focusOverflowInset)
                }

                recommendedContent
                    .frame(height: proxy.size.height - rowsTop(in: proxy))
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .environment(\.reloadAfterMediaCardAction) { _ in
            Task { await viewModel.refreshSilently() }
        }
        .task {
            await viewModel.load()
        }
        .onChange(of: viewModel.hubs.count) { _, _ in
            updateHeroMedia()
        }
        .onChange(of: focusModel.focusedMedia?.id) { _, _ in
            updateHeroMedia()
        }
        .onAppear {
            updateHeroMedia()
            updateInitialFocus()
            Task { await viewModel.refreshIfNeeded() }
        }
        .onChange(of: scenePhase) { _, newValue in
            guard newValue == .active else { return }
            Task { await viewModel.refreshIfNeeded() }
        }
    }

    private func rowsTop(in proxy: GeometryProxy) -> CGFloat {
        LayoutMetrics.heroRowsTop(
            screenHeight: proxy.size.height,
            posterScale: settingsManager.interface.posterSize.scale,
            heroSize: settingsManager.interface.heroSize,
        )
    }

    private var recommendedContent: some View {
        CardRails(
            rails: viewModel.hubs.filter(\.hasItems).map { hub in
                CardRail(
                    id: hub.id,
                    title: hub.title,
                    systemImage: HubIcon.systemImage(for: hub),
                    shape: shouldUseLandscape(for: hub) ? .landscape : .portrait,
                    items: hub.items,
                    onViewAll: hub.canShowViewAll ? { coordinator.showHubDetail(hub) } : nil,
                )
            },
            isLoading: viewModel.isLoading,
            snapsToRows: true,
            insets: NSDirectionalEdgeInsets(
                top: 0, leading: focusOverflowInset, bottom: 0, trailing: LayoutMetrics.pageMargin,
            ),
            onSelect: onSelectMedia,
        )
        .overlay(alignment: .topLeading) {
            Group {
                if let errorMessage = viewModel.errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                } else if !viewModel.hasContent, !viewModel.isLoading {
                    Text("common.empty.nothingToShow")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, focusOverflowInset)
        }
    }

    private func shouldUseLandscape(for hub: Hub) -> Bool {
        let identifier = hub.id.lowercased()
        return landscapeHubIdentifiers.contains { identifier.contains($0) }
    }

    private var defaultHeroMedia: MediaItem? {
        for hub in viewModel.hubs where hub.hasItems {
            if let item = hub.items.compactMap(\.playableItem).first {
                return item
            }
        }

        return nil
    }

    private func updateHeroMedia() {
        if let focused = focusModel.focusedMedia {
            if heroMedia?.id != focused.id {
                heroMedia = focused
            }
            return
        }

        if heroMedia == nil {
            heroMedia = defaultHeroMedia
        }
    }

    private func updateInitialFocus() {
        guard focusModel.focusedMedia == nil else { return }
        if let initial = heroMedia ?? defaultHeroMedia {
            focusModel.focusedMedia = initial
        }
    }
}
