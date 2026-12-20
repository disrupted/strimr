import SwiftUI

struct FavoriteChannelOrderView: View {
    @State private var model: FavoriteChannelOrderModel
    @Environment(\.dismiss) private var dismiss

    init(store: LiveTVStore) {
        _model = State(initialValue: FavoriteChannelOrderModel(store: store))
    }

    var body: some View {
        TaskModalNavigationView {
            List {
                if model.favorites.isEmpty {
                    Text("livetv.empty.favorites")
                }
                ForEach(Array(model.favorites.enumerated()), id: \.element.id) { index, channel in
                    HStack {
                        Image(systemName: "star.fill").foregroundStyle(.yellow)
                        Text(channel.displayTitle)
                        Spacer()
                        Button("livetv.favorites.moveUp", systemImage: "chevron.up") { model.move(index, by: -1) }
                            .labelStyle(.iconOnly)
                            .disabled(!model.canMove(index, by: -1))
                        Button("livetv.favorites.moveDown", systemImage: "chevron.down") { model.move(index, by: 1) }
                            .labelStyle(.iconOnly)
                            .disabled(!model.canMove(index, by: 1))
                    }
                }
            }
            .taskModalTitle("livetv.favorites.manage")
            .taskModalActions { Button("common.done") { dismiss() } }
        }
    }
}
