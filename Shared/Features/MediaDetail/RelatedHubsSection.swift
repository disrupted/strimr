import Observation
import SwiftUI

struct RelatedHubsSection: View {
    @Environment(MediaServices.self) private var mediaServices
    @Bindable var viewModel: MediaDetailViewModel
    @State private var selectedHub: Hub?
    let onSelectMedia: (MediaDisplayItem) -> Void

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Divider()

                relatedContent
            }
            .padding(.horizontal, LayoutMetrics.detailSectionMargin)
            .environment(\.railPageMargin, LayoutMetrics.detailSectionMargin)
            .padding(.bottom, 32)
        }
        .textCase(nil)
        .sheet(item: $selectedHub) { hub in
            NavigationStack {
                HubDetailView(
                    viewModel: HubDetailViewModel(hub: hub, services: mediaServices),
                    onSelectMedia: { media in
                        selectedHub = nil
                        onSelectMedia(media)
                    },
                )
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("hub.close") {
                            selectedHub = nil
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var relatedContent: some View {
        if let errorMessage = viewModel.relatedHubsErrorMessage {
            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .font(.facts)
        } else if viewModel.isLoadingRelatedHubs, viewModel.relatedHubs.isEmpty {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("media.detail.loadingRelated")
                    .font(.facts)
                    .foregroundStyle(.secondary)
            }
        } else if viewModel.relatedHubs.isEmpty {
            Text("media.detail.noRelated")
                .font(.facts)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(viewModel.relatedHubs) { hub in
                    MediaHubSection(
                        title: hub.title,
                        onViewAll: headerViewAllAction(for: hub),
                    ) {
                        MediaCarousel(
                            layout: .portrait,
                            items: hub.items,
                            showsLabels: true,
                            onViewAll: carouselViewAllAction(for: hub),
                            onSelectMedia: onSelectMedia,
                        )
                    }
                }
            }
        }
    }

    private func headerViewAllAction(for hub: Hub) -> (() -> Void)? {
        guard hub.canOpenDetail else { return nil }
        return { selectedHub = hub }
    }

    private func carouselViewAllAction(for hub: Hub) -> (() -> Void)? {
        guard hub.canShowViewAll else { return nil }
        return nil
    }
}
