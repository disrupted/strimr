import Foundation

/// The system's default cache is too small to keep the artwork of a library between launches.
nonisolated enum ArtworkSession {
    private static let diskCapacity = 500 * 1024 * 1024

    static let shared: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = URLCache(
            memoryCapacity: 0,
            diskCapacity: diskCapacity,
            directory: URL.cachesDirectory.appending(path: "Artwork", directoryHint: .isDirectory),
        )
        return URLSession(configuration: configuration)
    }()
}
