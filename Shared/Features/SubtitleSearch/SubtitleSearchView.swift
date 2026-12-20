import SwiftUI

struct SubtitleSearchView: View {
    @Environment(SettingsManager.self) private var settingsManager
    let itemID: String
    let titlePlaceholder: String
    let services: MediaServices
    let onAttached: (RemoteSubtitleResult) async -> Void

    var body: some View {
        SubtitleSearchContentView(
            itemID: itemID,
            titlePlaceholder: titlePlaceholder,
            services: services,
            preferences: settingsManager.playback.subtitleSearch,
            onPreferencesChange: settingsManager.setSubtitleSearchPreferences(_:),
            onAttached: onAttached,
        )
    }
}

private struct SubtitleSearchContentView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: SubtitleSearchViewModel
    let titlePlaceholder: String
    let onAttached: (RemoteSubtitleResult) async -> Void
    private let showsAdvancedOptions: Bool

    init(
        itemID: String,
        titlePlaceholder: String,
        services: MediaServices,
        preferences: SubtitleSearchPreferences,
        onPreferencesChange: @escaping (SubtitleSearchPreferences) -> Void,
        onAttached: @escaping (RemoteSubtitleResult) async -> Void,
    ) {
        _viewModel = State(initialValue: SubtitleSearchViewModel(
            itemID: itemID,
            services: services,
            preferences: preferences,
            onPreferencesChange: onPreferencesChange,
        ))
        self.titlePlaceholder = titlePlaceholder
        self.onAttached = onAttached
        showsAdvancedOptions = services.detail.supportsAdvancedSubtitleSearch
    }

    var body: some View {
        TaskModalNavigationView {
            subtitleSearchContent
                .task(id: viewModel.searchOptions) {
                    await viewModel.searchIfNeeded()
                }
                .taskModalTitle("subtitles.search.title")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("common.actions.cancel") { dismiss() }
                    }
                }
        }
    }

    private var subtitleSearchContent: some View {
        List {
            searchOptions
            resultsSection
        }
    }

    private var searchOptions: some View {
        Section {
            NavigationLink {
                SubtitleLanguageSelectionView(
                    languages: viewModel.languages,
                    selection: $viewModel.selectedLanguage,
                )
            } label: {
                LabeledContent("subtitles.search.language") {
                    Text(selectedLanguageName)
                        .foregroundStyle(.secondary)
                }
            }

            if showsAdvancedOptions {
                Toggle("subtitles.search.hearingImpaired", isOn: $viewModel.hearingImpaired)
                Toggle("subtitles.search.forced", isOn: $viewModel.forced)
                TextField(
                    "subtitles.search.releaseTitle",
                    text: $viewModel.title,
                    prompt: Text(titlePlaceholder),
                )
            }

            Button {
                Task { await viewModel.search() }
            } label: {
                if viewModel.isSearching {
                    ProgressView()
                } else {
                    Label("subtitles.search.action", systemImage: "magnifyingglass")
                }
            }
            .disabled(viewModel.isSearching || viewModel.attachingResultID != nil)
            .tint(.secondary)
            .centeredSubtitleSearchAction()
        }
        .disabled(viewModel.attachingResultID != nil)
    }

    private var selectedLanguageName: String {
        viewModel.languages.first { $0.code == viewModel.selectedLanguage }?.name
            ?? viewModel.selectedLanguage
    }

    @ViewBuilder
    private var resultsSection: some View {
        if let errorMessage = viewModel.errorMessage {
            Section {
                ContentUnavailableView(
                    "subtitles.search.error",
                    systemImage: "exclamationmark.triangle",
                    description: Text(errorMessage),
                )
            }
        } else if viewModel.hasSearched, viewModel.results.isEmpty {
            Section {
                ContentUnavailableView(
                    "subtitles.search.empty",
                    systemImage: "captions.bubble",
                    description: Text("subtitles.search.empty.description"),
                )
            }
        } else if !viewModel.results.isEmpty {
            Section("subtitles.search.results") {
                ForEach(viewModel.results) { result in
                    Button {
                        attach(result)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                if viewModel.bestMatchID == result.id {
                                    Label("subtitles.search.bestMatch", systemImage: "star.fill")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                }
                                Text(result.title)
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                Text(resultDetail(result))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer()
                            if viewModel.attachingResultID == result.id {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(viewModel.attachingResultID != nil)
                }
            }
        }
    }

    private func resultDetail(_ result: RemoteSubtitleResult) -> String {
        [result.language, result.codec.uppercased(), result.providerTitle]
            .compactMap(\.self)
            .filter { !$0.isEmpty }
            .joined(separator: " • ")
    }

    private func attach(_ result: RemoteSubtitleResult) {
        Task {
            guard await viewModel.attach(result) else { return }
            dismiss()
            await onAttached(result)
        }
    }
}

private struct SubtitleLanguageSelectionView: View {
    @Environment(\.dismiss) private var dismiss
    let languages: [SubtitleLanguageOption]
    @Binding var selection: String
    @State private var searchText = ""

    private var filteredLanguages: [SubtitleLanguageOption] {
        guard !searchText.isEmpty else { return languages }
        return languages.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
                || $0.code.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        List(filteredLanguages) { language in
            Button {
                selection = language.code
                dismiss()
            } label: {
                HStack {
                    Text(language.name)
                        .foregroundStyle(.primary)

                    Spacer()

                    Text(language.code.uppercased())
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)

                    if selection == language.code {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                    }
                }
                .contentShape(Rectangle())
            }
        }
        .navigationTitle("subtitles.search.language")
        .searchable(text: $searchText, prompt: "subtitles.search.language.search")
    }
}

private extension View {
    func centeredSubtitleSearchAction() -> some View {
        self
    }
}
