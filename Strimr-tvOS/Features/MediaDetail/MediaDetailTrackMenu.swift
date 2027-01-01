import UIKit

extension MediaDetailViewModel {
    /// The version, audio and subtitle choices of the loaded track selection, for the menu of a UIKit card.
    func trackMenuElements(libraryStore: LibraryStore?) -> [UIMenuElement] {
        var menus: [UIMenuElement] = []
        if showsVersionSelection {
            menus.append(UIMenu(
                title: String(localized: "media.versions.title"),
                image: UIImage(systemName: "film.stack"),
                children: versionMenuElements(libraryStore: libraryStore),
            ))
        }
        if !audioTracks.isEmpty {
            menus.append(UIMenu(
                title: String(localized: "player.settings.audio"),
                image: UIImage(systemName: "waveform"),
                children: audioMenuElements(),
            ))
        }
        if !subtitleTracks.isEmpty {
            menus.append(UIMenu(
                title: String(localized: "player.settings.subtitles"),
                image: UIImage(systemName: "captions.bubble"),
                children: subtitleMenuElements(),
            ))
        }
        return menus
    }

    func audioMenuElements() -> [UIMenuElement] {
        audioTracks.compactMap { track -> UIAction? in
            guard let id = track.id else { return nil }
            return UIAction(
                title: track.nameFirstMenuLabels.title,
                subtitle: track.nameFirstMenuLabels.detail,
                state: selectedAudioStreamID == id ? .on : .off,
            ) { [weak self] _ in
                Task { await self?.selectAudioStream(id: id) }
            }
        }
    }

    func subtitleMenuElements(onSearch: (() -> Void)? = nil) -> [UIMenuElement] {
        let off = UIAction(
            title: String(localized: "player.settings.subtitles.off"),
            state: selectedSubtitleStreamID == nil ? .on : .off,
        ) { [weak self] _ in
            Task { await self?.selectSubtitleStream(id: nil) }
        }
        let tracks = subtitleTracks.compactMap { track -> UIAction? in
            guard let id = track.id else { return nil }
            return UIAction(
                title: track.menuLabels.title,
                subtitle: track.menuLabels.detail,
                state: selectedSubtitleStreamID == id ? .on : .off,
            ) { [weak self] _ in
                Task { await self?.selectSubtitleStream(id: id) }
            }
        }
        guard let onSearch, canSearchSubtitles else { return [off] + tracks }
        let search = UIAction(
            title: String(localized: "subtitles.search.action"),
            image: UIImage(systemName: "magnifyingglass"),
        ) { _ in onSearch() }
        return [off] + tracks + [UIMenu(options: .displayInline, children: [search])]
    }

    func editionMenuElements() -> [UIMenuElement] {
        let current = media.mediaItem
        return ([current] + otherEditions).sorted(by: MediaItem.editionOrder).map { edition in
            UIAction(
                title: edition.editionLabel, subtitle: runtimeText(for: edition),
                state: edition.id == current.id ? .on : .off,
            ) { [weak self] _ in
                guard edition.id != current.id else { return }
                self?.selectEdition(edition)
            }
        }
    }

    func versionMenuElements(libraryStore: LibraryStore?) -> [UIMenuElement] {
        let automatic = UIAction(
            title: String(localized: "media.versions.automatic"),
            subtitle: automaticVersion?.displayLabel(among: versions),
            state: hasVersionPreference ? .off : .on,
        ) { [weak self] _ in
            Task { await self?.selectVersion(id: nil) }
        }
        let labels = versionLabels
        let choices = versions.enumerated().map { index, version in
            let isChecked = hasVersionPreference && (selectedVersionID.map { version.matchesVersionID($0) } ?? false)
            return UIAction(
                title: labels[index],
                subtitle: version.isAvailable ? version.mediaLabel : String(localized: "media.versions.unavailable"),
                attributes: version.isAvailable && version.id != nil ? [] : .disabled,
                state: isChecked ? .on : .off,
            ) { [weak self] _ in
                guard let id = version.id else { return }
                Task { await self?.selectVersion(id: id) }
            }
        }
        let copies = listsCopiesWithVersions ? copyMenuElements(libraryStore: libraryStore) : []
        return [automatic, UIMenu(options: .displayInline, children: choices)] + copies
    }

    func copyMenuElements(libraryStore: LibraryStore?) -> [UIMenuElement] {
        guard let libraryStore else { return [] }
        return copiesByServer.map { group in
            UIMenu(
                title: String(localized: "media.availableOn \(group.serverName)"),
                options: .displayInline,
                children: group.copies.map { copy in
                    let details = [
                        copy.details.subtitle(for: copy.media, libraryStore: libraryStore),
                        copy.isReachable ? nil : String(localized: "media.availableOn.offline"),
                    ].compactMap(\.self)
                    return UIAction(
                        title: copy.details.title(for: copy.media, libraryStore: libraryStore),
                        subtitle: details.isEmpty ? nil : details.joined(separator: " · "),
                        image: UIImage(systemName: "server.rack"),
                        attributes: copy.isReachable ? [] : .disabled,
                    ) { [weak self] _ in
                        self?.selectCopy(copy)
                    }
                },
            )
        }
    }
}
