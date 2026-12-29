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

    /// For pictures another session loaded. Their address must change with the picture.
    @concurrent
    static func storedData(for url: URL, in cache: URLCache) async -> Data? {
        cache.cachedResponse(for: URLRequest(url: url))?.data
    }

    static func store(_ data: Data, for url: URL, in cache: URLCache) {
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Cache-Control": "max-age=31536000"],
        ) else { return }
        cache.storeCachedResponse(CachedURLResponse(response: response, data: data), for: URLRequest(url: url))
    }

    private static let maximumAge: TimeInterval = 60 * 60

    /// Plex addresses a show's background by the last update of the episode it comes with, so a changed picture can
    /// keep its address. Asks again for a cached one older than an hour and returns it when it is another picture.
    static func changedData(for url: URL) async -> Data? {
        var request = URLRequest(url: url)
        guard let cached = shared.configuration.urlCache?.cachedResponse(for: request),
              let date = (cached.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Date").flatMap(httpDate),
              date.timeIntervalSinceNow < -maximumAge
        else { return nil }
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode, (200 ..< 300).contains(status)
        else { return nil }
        return data == cached.data ? nil : data
    }

    private static func httpDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: value)
    }
}
