#if DEBUG
    import Foundation

    /// Enabled with `-DemoManagement YES`, so the Manage screens can be shown without a server.
    @MainActor
    final class DemoManagement: MediaManagementService {
        static var isEnabled: Bool {
            UserDefaults.standard.bool(forKey: "DemoManagement")
        }

        private static let providers: [String?] = ["tmdb", "fanarttv", nil]
        private static let languages: [String?] = ["en", nil, "de", "fr"]

        private let catalog: DemoCatalog
        private let artworkURL: (String) -> URL
        private var chosenArtwork: [String: String] = [:]
        private var matches: [String: String] = [:]

        init(catalog: DemoCatalog, artworkURL: @escaping (String) -> URL) {
            self.catalog = catalog
            self.artworkURL = artworkURL
        }

        private func answer() async throws {
            try await Task.sleep(for: .milliseconds(400))
        }

        static func subtitles(
            for item: MediaItem,
            language: String,
            hearingImpaired: Bool,
            forced: Bool,
        ) async throws -> [RemoteSubtitleResult] {
            try await Task.sleep(for: .milliseconds(700))
            let name = item.title.split { !$0.isLetter && !$0.isNumber }.joined(separator: ".")
            let languageName = Locale.current.localizedString(forLanguageCode: language) ?? language
            let releases = ["2160p.WEB-DL.DDP5.1.Atmos", "1080p.BluRay.x264", "2160p.UHD.BluRay.REMUX", "720p.WEBRip"]
            return releases.enumerated().map { index, release in
                RemoteSubtitleResult(
                    id: "\(item.id)-\(language)-\(index)",
                    title: [name, item.year.map(String.init), release, hearingImpaired ? "SDH" : nil]
                        .compactMap(\.self).joined(separator: "."),
                    language: languageName,
                    codec: index == 2 ? "ass" : "srt",
                    providerTitle: index.isMultiple(of: 2) ? "OpenSubtitles" : "Podnapisi",
                    isExactMatch: index == 0,
                    matchScore: 1 - Double(index) * 0.2,
                    isForced: forced,
                )
            }
        }

        let supportsAnalyze = true
        let supportsLibraryTrash = true
        let supportsUnmatch = true

        func refreshMetadata(itemID _: String) async throws {
            try await answer()
        }

        func analyze(itemID _: String) async throws {
            try await answer()
        }

        func scanLibrary(id _: String) async throws {
            try await answer()
        }

        func refreshLibraryMetadata(id _: String) async throws {
            try await answer()
        }

        func analyzeLibrary(id _: String) async throws {
            try await answer()
        }

        func emptyLibraryTrash(id _: String) async throws {
            try await answer()
        }

        func artworkKinds(for item: MediaItem) -> [EditableArtworkKind] {
            switch item.type {
            case .movie, .series: [.poster, .background, .logo]
            case .season: [.poster]
            case .episode: [.thumb]
            default: []
            }
        }

        func artworkOptions(for item: MediaItem, kind: EditableArtworkKind) async throws -> [ArtworkOption] {
            try await answer()
            let paths: [String] = catalog.allTitles.compactMap { title in
                switch kind {
                case .poster: title.thumbPath
                case .background, .thumb, .banner: title.artPath
                case .logo: title.logoPath
                }
            }
            let ownPath = switch kind {
            case .poster: item.thumbPath
            case .background, .thumb, .banner: item.artPath
            case .logo: item.logoPath
            }
            let ordered = ([ownPath].compactMap(\.self) + paths.filter { $0 != ownPath }).prefix(18)
            let chosen = chosenArtwork["\(item.id)-\(kind.rawValue)"] ?? ordered.first
            return ordered.enumerated().map { index, path in
                ArtworkOption(
                    id: path,
                    previewURL: artworkURL(path),
                    source: path,
                    provider: Self.providers[index % Self.providers.count],
                    width: nil,
                    height: nil,
                    language: kind == .background ? nil : Self.languages[index % Self.languages.count],
                    isSelected: path == chosen,
                )
            }
        }

        func selectArtwork(_ option: ArtworkOption, for item: MediaItem, kind: EditableArtworkKind) async throws {
            try await answer()
            chosenArtwork["\(item.id)-\(kind.rawValue)"] = option.id
        }

        func uploadArtwork(_: ArtworkUpload, for _: MediaItem, kind _: EditableArtworkKind) async throws {
            try await answer()
        }

        func deletionImpact(of item: MediaItem) async throws -> MediaDeletionImpact {
            try await answer()
            return switch item.type {
            case .series, .season: .episodes(count: max(1, catalog.episodes(ofSeason: item.id).count))
            default: .files(count: 1, totalSize: 18_400_000_000)
            }
        }

        func delete(_: MediaItem) async throws {
            try await answer()
        }

        func searchMatches(for item: MediaItem, title: String, year: Int?) async throws -> [MatchCandidate] {
            try await answer()
            let current = matches[item.id] ?? item.id
            let candidates = catalog.allTitles.filter { $0.type == item.type }
            let found = candidates
                .filter { $0.title.localizedStandardContains(title) && (year == nil || $0.year == year) }
            return (found.isEmpty ? Array(candidates.prefix(8)) : found).map { title in
                MatchCandidate(
                    id: title.id,
                    title: title.title,
                    year: title.year,
                    posterURL: title.thumbPath.map(artworkURL),
                    provider: "tmdb",
                    isCurrent: title.id == current,
                    payload: .plex(guid: title.id),
                )
            }
        }

        func applyMatch(_ candidate: MatchCandidate, to item: MediaItem) async throws {
            try await answer()
            matches[item.id] = candidate.id
        }

        func unmatch(itemID: String) async throws {
            try await answer()
            matches[itemID] = nil
        }

        func editableMetadataFields(for _: MediaItem) -> [MetadataField] {
            []
        }

        func loadMetadataDraft(for _: MediaItem) async throws -> MetadataDraft {
            throw DemoMediaError.unsupported
        }

        func saveMetadata(_: MetadataDraft, original _: MetadataDraft, for _: MediaItem) async throws {}

        func metadataSuggestions(for _: MetadataField, item _: MediaItem) async throws -> [String] {
            []
        }

        func supportsAdvancedSettings(for _: MediaItem) -> Bool {
            false
        }

        func advancedSettings(itemID _: String) async throws -> [ItemSetting] {
            []
        }

        func updateAdvancedSetting(_: ItemSetting, value _: String, itemID _: String) async throws {}
    }
#endif
