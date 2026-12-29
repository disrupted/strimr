import Foundation
@testable import Strimr
import Testing

@MainActor
struct JellyfinArtworkCacheTests {
    private let picture = Data("picture".utf8)

    private func adapter(_ stub: HTTPStub, cache: URLCache) -> JellyfinMediaServiceAdapter {
        let connection = JellyfinConnection(
            baseURL: URL(string: "https://jellyfin.example.test")!,
            serverID: "server-1",
            serverName: "Server",
            serverVersion: "10.10.0",
            userID: "user-1",
            username: "user",
        )
        let context = JellyfinAPIContext(session: stub.session)
        context.configure(connection: connection, token: "token")
        return JellyfinMediaServiceAdapter(
            context: context,
            server: connection.serverIdentity,
            artworkDiskCache: cache,
        )
    }

    private func makeCache() -> URLCache {
        URLCache(
            memoryCapacity: 1024 * 1024,
            diskCapacity: 50 * 1024 * 1024,
            directory: URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory),
        )
    }

    @Test func `a tagged picture is stored without the token`() async throws {
        let picture = picture
        let stub = HTTPStub { _ in HTTPStub.Response(body: picture) }
        let cache = makeCache()
        let path = JellyfinArtworkPath.make(ownerID: UUID().uuidString, type: "Primary", tag: "a")

        let loaded = try await adapter(stub, cache: cache).artwork(path: path, width: 100, height: 100)

        #expect(loaded == .data(picture))
        let url = try #require(stub.requests.first?.url)
        #expect(!url.absoluteString.contains("token"))
        #expect(await ArtworkSession.storedData(for: url, in: cache) == picture)
    }

    @Test func `a stored picture needs no request`() async throws {
        let stub = HTTPStub()
        let cache = makeCache()
        let owner = UUID().uuidString
        let url = try #require(URL(
            string: "https://jellyfin.example.test/Items/\(owner)/Images/Primary?quality=90&tag=a&maxWidth=100&maxHeight=100",
        ))
        ArtworkSession.store(picture, for: url, in: cache)

        let loaded = try await adapter(stub, cache: cache).artwork(
            path: JellyfinArtworkPath.make(ownerID: owner, type: "Primary", tag: "a"), width: 100, height: 100,
        )

        #expect(loaded == .data(picture))
        #expect(stub.requests.isEmpty)
    }

    @Test func `a picture without a tag is not stored`() async throws {
        let picture = picture
        let stub = HTTPStub { _ in HTTPStub.Response(body: picture) }
        let cache = makeCache()
        let path = JellyfinArtworkPath.makeChapter(ownerID: UUID().uuidString, index: 1, tag: nil)

        _ = try await adapter(stub, cache: cache).artwork(path: path, width: 100, height: 100)

        let url = try #require(stub.requests.first?.url)
        #expect(await ArtworkSession.storedData(for: url, in: cache) == nil)
    }
}
