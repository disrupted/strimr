import UIKit

extension MediaDetailViewModel {
    /// The version, audio and subtitle choices of the loaded track selection, for the menu of a UIKit card.
    func trackMenuElements() -> [UIMenuElement] {
        var menus: [UIMenuElement] = []
        if showsVersionSelection {
            menus.append(UIMenu(
                title: String(localized: "media.versions.title"),
                image: UIImage(systemName: "film.stack"),
                children: versionMenuElements(),
            ))
        }
        if !audioTracks.isEmpty {
            let tracks = audioTracks.compactMap { track -> UIAction? in
                guard let id = track.id else { return nil }
                return UIAction(
                    title: track.displayTitle,
                    subtitle: track.secondaryTitle,
                    state: selectedAudioStreamID == id ? .on : .off,
                ) { [weak self] _ in
                    Task { await self?.selectAudioStream(id: id) }
                }
            }
            menus.append(UIMenu(
                title: String(localized: "player.settings.audio"),
                image: UIImage(systemName: "waveform"),
                children: tracks,
            ))
        }
        if !subtitleTracks.isEmpty {
            let off = UIAction(
                title: String(localized: "player.settings.subtitles.off"),
                state: selectedSubtitleStreamID == nil ? .on : .off,
            ) { [weak self] _ in
                Task { await self?.selectSubtitleStream(id: nil) }
            }
            let tracks = subtitleTracks.compactMap { track -> UIAction? in
                guard let id = track.id else { return nil }
                return UIAction(
                    title: track.displayTitle,
                    subtitle: track.secondaryTitle,
                    state: selectedSubtitleStreamID == id ? .on : .off,
                ) { [weak self] _ in
                    Task { await self?.selectSubtitleStream(id: id) }
                }
            }
            menus.append(UIMenu(
                title: String(localized: "player.settings.subtitles"),
                image: UIImage(systemName: "captions.bubble"),
                children: [off] + tracks,
            ))
        }
        return menus
    }

    private func versionMenuElements() -> [UIMenuElement] {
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
                subtitle: version.isAvailable ? version.detailLabel : String(localized: "media.versions.unavailable"),
                attributes: version.isAvailable && version.id != nil ? [] : .disabled,
                state: isChecked ? .on : .off,
            ) { [weak self] _ in
                guard let id = version.id else { return }
                Task { await self?.selectVersion(id: id) }
            }
        }
        return [automatic, UIMenu(options: .displayInline, children: choices)]
    }
}
