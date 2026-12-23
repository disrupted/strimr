import Foundation

struct Hub: Identifiable, Hashable, Codable {
    let id: String
    let key: String
    let hubKey: String?
    let title: String
    let size: Int
    let more: Bool?
    let items: [MediaDisplayItem]
    /// Server of a provider hub; `nil` for rows merged across servers.
    var server: ServerIdentity? = nil

    /// Continue Watching of one library.
    var isContinueWatching: Bool {
        id.lowercased().contains("inprogress")
    }

    func removingItem(id: String) -> Hub {
        let items = items.filter { $0.id != id }
        return Hub(
            id: self.id, key: key, hubKey: hubKey, title: title, size: size - (self.items.count - items.count),
            more: more, items: items, server: server,
        )
    }

    var hasItems: Bool {
        !items.isEmpty
    }

    var hasMoreItems: Bool {
        more == true
    }

    /// Rows merged across servers have no server to load more items from.
    var canOpenDetail: Bool {
        server != nil && PlexEndpoint(key: key) != nil
    }

    var canShowViewAll: Bool {
        hasMoreItems && canOpenDetail
    }
}
