import Foundation
@testable import Strimr
import Testing

@MainActor
struct ExtraKindTests {
    private let plex = ServerIdentity(provider: .plex, id: "plex-1")
    private let jellyfin = ServerIdentity(provider: .jellyfin, id: "jellyfin-1")

    private func plexItem(type: String, subtype: String) throws -> MediaItem {
        let json = """
        {"ratingKey": "1", "key": "/library/metadata/1", "guid": "local://1", "type": "\(type)", "title": "Extra",
        "subtype": "\(subtype)"}
        """
        return try MediaItem(plexItem: JSONDecoder().decode(PlexItem.self, from: Data(json.utf8)), server: plex)
    }

    @Test(arguments: [
        ("trailer", ExtraKind.trailer), ("behindTheScenes", .behindTheScenes), ("deletedScene", .deletedScene),
    ])
    func `a Plex extra has the kind of its subtype`(subtype: String, kind: ExtraKind) throws {
        let extra = try plexItem(type: "clip", subtype: subtype)

        #expect(extra.extraKind == kind)
        #expect(extra.secondaryLabel == kind.title)
    }

    @Test func `an unknown kind has no label`() throws {
        #expect(try plexItem(type: "clip", subtype: "somethingNew").secondaryLabel == nil)
    }

    @Test(arguments: [("Trailer", ExtraKind.trailer), ("BehindTheScenes", .behindTheScenes)])
    func `a Jellyfin extra has the kind of its extra type`(extraType: String, kind: ExtraKind) throws {
        let json = #"{"Id": "1", "Name": "Extra", "Type": "Video", "ExtraType": "\#(extraType)"}"#
        let item = try JSONDecoder().decode(JellyfinItem.self, from: Data(json.utf8))

        #expect(MediaItem(jellyfinItem: item, server: jellyfin).extraKind == kind)
    }
}
