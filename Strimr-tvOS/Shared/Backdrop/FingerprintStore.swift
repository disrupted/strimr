import UIKit

/// Fingerprints of the pictures seen so far and which ones each show's page uses, kept between launches.
final class FingerprintStore {
    static let shared = FingerprintStore()

    private nonisolated struct File: Codable {
        var fingerprints: [String: Data] = [:]
        var pages: [String: [String]] = [:]
    }

    private static let limit = 3000
    private static let saveDelay: Duration = .seconds(3)

    private let url: URL
    private var fingerprints: [String: ArtworkFingerprint] = [:]
    private var pages: [String: [String]] = [:]
    private var running: [String: Task<ArtworkFingerprint?, Never>] = [:]
    private var pendingSave: Task<Void, Never>?
    private lazy var loading = Task { await load() }

    init(url: URL = .cachesDirectory.appending(path: "BackdropFingerprints.plist")) {
        self.url = url
    }

    static func key(server: ServerIdentity, path: String) -> String {
        "\(server.id)|\(stablePath(path))"
    }

    /// Plex ends the path of a show's background with the last update of whatever item it came with.
    static func stablePath(_ path: String) -> String {
        path.replacing(/\/art\/\d+$/, with: "/art")
    }

    subscript(key: String) -> ArtworkFingerprint? {
        fingerprints[key]
    }

    func waitUntilLoaded() async {
        await loading.value
    }

    /// Those of all episodes the page shows, added up. Nil until every one of them is known.
    func episodes(ofPage page: String) -> ArtworkFingerprint? {
        guard let keys = pages[page], !keys.isEmpty else { return nil }
        let found = keys.compactMap { fingerprints[$0] }
        return found.count == keys.count ? ArtworkFingerprint(sum: found) : nil
    }

    func setEpisodes(_ keys: [String], ofPage page: String) {
        guard pages[page] != keys else { return }
        pages[page] = keys
        save()
    }

    func fingerprint(_ key: String, of image: @escaping () async -> UIImage?) async -> ArtworkFingerprint? {
        await waitUntilLoaded()
        if let known = fingerprints[key] {
            return known
        }
        let task = running[key] ?? Task {
            defer { running[key] = nil }
            guard let image = await image()?.cgImage, let made = await ArtworkFingerprint.make(from: image)
            else { return nil }
            if fingerprints.count >= Self.limit {
                fingerprints.removeAll()
                pages.removeAll()
            }
            fingerprints[key] = made
            save()
            return made
        }
        running[key] = task
        return await task.value
    }

    func forget(_ key: String) {
        fingerprints[key] = nil
        save()
    }

    private func load() async {
        let url = url
        let (stored, storedPages) = await Task.detached(priority: .userInitiated) {
            let file = (try? PropertyListDecoder().decode(File.self, from: Data(contentsOf: url))) ?? File()
            return (file.fingerprints.compactMapValues(ArtworkFingerprint.init(data:)), file.pages)
        }.value
        fingerprints.merge(stored) { new, _ in new }
        pages.merge(storedPages) { new, _ in new }
    }

    private func save() {
        pendingSave?.cancel()
        pendingSave = Task {
            try? await Task.sleep(for: Self.saveDelay)
            guard !Task.isCancelled else { return }
            let (fingerprints, pages, url) = (fingerprints, pages, url)
            await Task.detached(priority: .utility) {
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                let file = File(fingerprints: fingerprints.mapValues(\.data), pages: pages)
                try? encoder.encode(file).write(to: url, options: .atomic)
            }.value
        }
    }
}
