import Foundation
import Observation

struct SubtitleLanguageOption: Hashable, Identifiable {
    let code: String
    let name: String

    var id: String {
        code
    }

    static let all: [SubtitleLanguageOption] = Locale.LanguageCode.isoLanguageCodes
        .map(\.identifier)
        .reduce(into: Set<String>()) { $0.insert($1) }
        .map { code in
            SubtitleLanguageOption(
                code: code,
                name: Locale.current.localizedString(forLanguageCode: code) ?? code,
            )
        }
        .sorted {
            let comparison = $0.name.localizedCaseInsensitiveCompare($1.name)
            return comparison == .orderedSame ? $0.code < $1.code : comparison == .orderedAscending
        }
}

@MainActor
@Observable
final class SubtitleSearchViewModel {
    struct SearchOptions: Hashable {
        let language: String
        let hearingImpaired: Bool
        let forced: Bool
    }

    var selectedLanguage: String
    var hearingImpaired: Bool
    var forced: Bool
    var title = ""
    var results: [RemoteSubtitleResult] = []
    var isSearching = false
    var attachingResultID: String?
    var errorMessage: String?
    var hasSearched = false

    let languages = SubtitleLanguageOption.all

    private let itemID: String
    private let services: MediaServices
    /// The device language until the account's subtitle language is known.
    private var defaultLanguage: String
    private var hasResolvedAccountLanguage = false
    private var hasAccountLanguage = false
    private let onPreferencesChange: (SubtitleSearchPreferences) -> Void
    private var preferences: SubtitleSearchPreferences
    private var completedOptions: SearchOptions?
    private var searchGeneration = 0

    init(
        itemID: String,
        services: MediaServices,
        preferences: SubtitleSearchPreferences = SubtitleSearchPreferences(),
        onPreferencesChange: @escaping (SubtitleSearchPreferences) -> Void = { _ in },
    ) {
        self.itemID = itemID
        self.services = services
        self.preferences = preferences
        self.onPreferencesChange = onPreferencesChange
        let preferred = Locale.preferredLanguages.first ?? "en"
        let deviceLanguage = Locale.Language(identifier: preferred).languageCode?.identifier ?? "en"
        defaultLanguage = deviceLanguage
        selectedLanguage = preferences.language ?? deviceLanguage
        // Servers without these options hide their toggles, so a saved value could not be turned off there.
        let supportsAdvancedOptions = services.detail.supportsAdvancedSubtitleSearch
        hearingImpaired = supportsAdvancedOptions && preferences.hearingImpaired
        forced = supportsAdvancedOptions && preferences.forced
    }

    var searchOptions: SearchOptions {
        SearchOptions(language: selectedLanguage, hearingImpaired: hearingImpaired, forced: forced)
    }

    var bestMatchID: String? {
        results.bestMatch?.id
    }

    /// Reappearing after the language list was pushed must not repeat a search that already completed.
    func searchIfNeeded() async {
        await resolveAccountLanguageIfNeeded()
        guard !Task.isCancelled, completedOptions != searchOptions || !hasSearched else { return }
        await search()
    }

    func search() async {
        guard attachingResultID == nil else { return }
        let options = searchOptions
        searchGeneration += 1
        let generation = searchGeneration
        isSearching = true
        errorMessage = nil
        if completedOptions != options {
            results = []
            hasSearched = false
        }
        rememberPreferences()
        defer {
            if generation == searchGeneration {
                isSearching = false
            }
        }

        do {
            let values = try await services.detail.searchSubtitles(
                itemID: itemID,
                language: options.language,
                hearingImpaired: options.hearingImpaired,
                forced: options.forced,
                title: title,
            )
            guard generation == searchGeneration, !Task.isCancelled else { return }
            results = values.rankedByMatch()
            hasSearched = true
            completedOptions = options
        } catch {
            guard generation == searchGeneration, !Task.isCancelled, !error.isCancellation else { return }
            ErrorReporter.capture(error)
            errorMessage = error.localizedDescription
        }
    }

    private func resolveAccountLanguageIfNeeded() async {
        guard !hasResolvedAccountLanguage else { return }
        guard let service = services.accountPreferences else {
            hasResolvedAccountLanguage = true
            return
        }
        do {
            let account = try await service.load()
            hasResolvedAccountLanguage = true
            guard let language = AccountLanguageCode.normalized(account.subtitleLanguage) else { return }
            // A language picked while the account was loading wins over it.
            if preferences.language == nil, selectedLanguage == defaultLanguage {
                selectedLanguage = language
            }
            defaultLanguage = language
            hasAccountLanguage = true
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return }
            hasResolvedAccountLanguage = true
            ErrorReporter.capture(error)
        }
    }

    private func rememberPreferences() {
        var updated = preferences
        // A saved language matching the account one is dropped too, so the sheet follows later account changes.
        if hasAccountLanguage || selectedLanguage != preferences.language ?? defaultLanguage {
            updated.language = selectedLanguage == defaultLanguage ? nil : selectedLanguage
        }
        if services.detail.supportsAdvancedSubtitleSearch {
            updated.hearingImpaired = hearingImpaired
            updated.forced = forced
        }
        guard updated != preferences else { return }
        preferences = updated
        onPreferencesChange(updated)
    }

    func attach(_ result: RemoteSubtitleResult) async -> Bool {
        guard attachingResultID == nil else { return false }
        attachingResultID = result.id
        errorMessage = nil
        defer { attachingResultID = nil }

        do {
            try await services.detail.installSubtitle(itemID: itemID, result: result)
            return true
        } catch {
            guard !Task.isCancelled, !error.isCancellation else { return false }
            ErrorReporter.capture(error)
            errorMessage = error.localizedDescription
            return false
        }
    }
}
