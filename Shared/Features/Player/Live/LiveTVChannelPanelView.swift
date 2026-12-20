import SwiftUI

/// The channel list over the player: what is on each channel, to zap without leaving playback.
struct LiveTVChannelPanelView: View {
    let channels: [LiveTVChannel]
    let currentIndex: Int?
    let store: LiveTVStore?
    let onSelect: (Int) -> Void
    let onClose: () -> Void

    @State private var favoritesOnly = false
    @FocusState private var focusedIndex: Int?

    private let shape = RoundedRectangle(cornerRadius: LayoutMetrics.overlayCornerRadius, style: .continuous)

    private var entries: [(index: Int, channel: LiveTVChannel)] {
        channels.enumerated()
            .filter { !favoritesOnly || $0.element.isFavorite }
            .map { ($0.offset, $0.element) }
    }

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("livetv.player.channels")
                            .font(.sectionTitle)
                            .foregroundStyle(.textPrimary)
                        Spacer(minLength: 8)
                        Button("common.done", systemImage: "xmark", action: onClose)
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .foregroundStyle(.textSecondary)
                    }
                    HStack(spacing: LayoutMetrics.chipSpacing) {
                        Button { favoritesOnly = false } label: { Text("livetv.guide.filter.all") }
                            .buttonStyle(.chip(isSelected: !favoritesOnly))
                        Button { favoritesOnly = true } label: { Text("livetv.shelf.favorites") }
                            .buttonStyle(.chip(isSelected: favoritesOnly))
                    }
                    ScrollViewReader { reader in
                        ScrollView {
                            LazyVStack(spacing: 8) {
                                ForEach(entries, id: \.index) { entry in
                                    row(entry.channel, index: entry.index)
                                        .id(entry.index)
                                }
                            }
                            .padding(.vertical, 8)
                            .padding(.horizontal, focusLiftInset)
                        }
                        .padding(.horizontal, -focusLiftInset)
                        .onAppear {
                            if let currentIndex {
                                reader.scrollTo(currentIndex, anchor: .center)
                                focusedIndex = currentIndex
                            }
                        }
                    }
                }
                .padding(panelPadding)
                .frame(width: min(panelWidth, proxy.size.width * 0.9))
                .frame(maxHeight: .infinity)
                .overlayPanelSurface(in: shape)
                .padding(.vertical, 24)
                .padding(.trailing, 24)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func row(_ channel: LiveTVChannel, index: Int) -> some View {
        let program = store?.currentProgram(on: channel.identity)
        let isCurrent = index == currentIndex
        return Button { onSelect(index) } label: {
            HStack(spacing: 12) {
                ZStack {
                    Rectangle().fill(.surfaceSubtle)
                    if let path = program?.thumbPath ?? program?.artPath {
                        ArtworkPathView(path: path, width: 240, height: 135)
                    } else {
                        LiveTVChannelLogo(channel: channel)
                            .padding(6)
                    }
                }
                .frame(width: thumbnailWidth, height: thumbnailWidth * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(channel.displayTitle)
                        .font(.cardMetadata)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(program?.showTitle ?? channel.title)
                        .font(.rowTitle)
                        .lineLimit(1)
                    if let program {
                        CardProgressBar(progress: program.progress)
                    }
                }
                Spacer(minLength: 0)
                if isCurrent {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.selectionAccent)
                        .accessibilityLabel(Text("livetv.player.currentChannel"))
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .focused($focusedIndex, equals: index)
        .buttonStyle(.plain)
        .background(isCurrent ? Color.surfaceRaised : .clear, in: RoundedRectangle(cornerRadius: 12))
    }

    private var panelWidth: CGFloat {
        400
    }

    /// Room for the focused row to grow without being clipped by the list.
    private var focusLiftInset: CGFloat {
        0
    }

    private var panelPadding: CGFloat {
        16
    }

    private var thumbnailWidth: CGFloat {
        96
    }
}

/// The channel list over the player and the controls, with a scrim that closes it.
struct LiveTVChannelPanelOverlay: View {
    let viewModel: PlayerViewModel
    @Binding var isPresented: Bool
    let onSelectChannel: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if isPresented, let services = viewModel.artworkServices {
                Color.overlayScrim
                    .ignoresSafeArea()
                    .onTapGesture { isPresented = false }
                    .transition(.opacity)
                LiveTVChannelPanelView(
                    channels: viewModel.liveChannels,
                    currentIndex: viewModel.liveChannelIndex,
                    store: viewModel.liveStore,
                    onSelect: { index in
                        isPresented = false
                        onSelectChannel(index)
                    },
                    onClose: { isPresented = false },
                )
                .environment(services)
                .transition(.move(edge: .trailing))
            }
        }
        .animation(Motion.animation(Motion.panel, reduceMotion: reduceMotion), value: isPresented)
    }
}
