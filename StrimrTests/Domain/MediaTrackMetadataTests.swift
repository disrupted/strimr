@testable import Strimr
import Testing

struct MediaTrackMetadataTests {
    @Test func `shows a plex stream name that the display title lacks`() {
        let track = Self.track(title: "VFQ", displayTitle: "Français (EAC3 5.1)")

        #expect(track.secondaryTitle == "VFQ")
        #expect(track.summaryTitle == "VFQ · Français (EAC3 5.1)")
    }

    @Test func `hides a stream name already in the display title`() {
        let lowercased = Self.track(title: "français", displayTitle: "Français (EAC3 5.1)")
        let label = Self.track(title: "SDH", displayTitle: "English SDH")
        let jellyfin = Self.track(title: "VFF", displayTitle: "VFF - French - Dolby Digital+ - 5.1 - Default")

        for track in [lowercased, label, jellyfin] {
            #expect(track.secondaryTitle == nil)
            #expect(track.summaryTitle == track.displayTitle)
        }
    }

    @Test func `ignores missing or blank stream names`() {
        #expect(Self.track(title: nil, displayTitle: "English (AC3 5.1)").secondaryTitle == nil)
        #expect(Self.track(title: "  ", displayTitle: "English (AC3 5.1)").secondaryTitle == nil)
    }

    @Test func `falls back to the stream name without a display title`() {
        #expect(Self.track(title: "Commentary", displayTitle: "").summaryTitle == "Commentary")
    }

    @Test(arguments: [
        ("eac3", "English (EAC3 7.1)", "English", "EAC3 7.1"),
        ("dca", "English (DTS-HD MA 5.1)", "English", "DTS-HD MA 5.1"),
        ("srt", "English SDH (SRT External)", "English SDH", "SRT External"),
    ])
    func `splits the format off a plex title`(codec: String, displayTitle: String, title: String, detail: String) {
        let labels = Self.track(title: nil, displayTitle: displayTitle, codec: codec).menuLabels

        #expect(labels.title == title)
        #expect(labels.detail == detail)
    }

    @Test func `keeps parentheses that hold no format`() {
        let brazilian = Self.track(title: nil, displayTitle: "Portuguese (Brazil)", codec: "srt")
        let simplified = Self.track(title: nil, displayTitle: "Chinese (Simplified) (SRT)", codec: "srt")

        #expect(brazilian.menuLabels.title == "Portuguese (Brazil)")
        #expect(brazilian.menuLabels.detail == nil)
        #expect(simplified.menuLabels.title == "Chinese (Simplified)")
    }

    @Test func `shows the format and the stream name on the second line`() {
        let track = Self.track(title: "Commentary", displayTitle: "English (EAC3 2.0)")

        #expect(track.menuLabels.detail == "EAC3 2.0 · Commentary")
    }

    @Test func `names a button after the language, adding only what tells tracks apart`() {
        let main = Self.track(id: 1, title: nil, displayTitle: "English (EAC3 7.1)")
        let commentary = Self.track(id: 2, title: "Commentary", displayTitle: "English (EAC3 2.0)")
        let other = Self.track(id: 3, title: nil, displayTitle: "English (EAC3 5.1)")

        #expect(main.shortTitle(among: [main, commentary]) == "English")
        #expect(commentary.shortTitle(among: [main, commentary]) == "English · Commentary")
        #expect(main.shortTitle(among: [main, commentary, other]) == "English · EAC3 7.1")
    }

    @Test func `names a track without a display title once`() {
        let track = Self.track(title: "Commentary", displayTitle: "")

        #expect(track.shortTitle(among: [track]) == "Commentary")
        #expect(track.menuLabels.detail == nil)
    }

    @Test func `puts a name of its own first`() {
        let commentary = Self.track(title: "Commentary with the director", displayTitle: "English (EAC3 2.0)")
        let plain = Self.track(title: "English Dolby Digital Plus 5.1", displayTitle: "English (EAC3 5.1)")

        #expect(commentary.nameFirstMenuLabels.title == "Commentary with the director")
        #expect(commentary.nameFirstMenuLabels.detail == "English · EAC3 2.0")
        #expect(plain.ownName == nil)
        #expect(plain.nameFirstMenuLabels.title == "English")
    }

    private static func track(
        id: Int = 1, title: String?, displayTitle: String, codec: String = "eac3",
    ) -> MediaTrackMetadata {
        MediaTrackMetadata(
            id: id,
            sourceIndex: 1,
            codec: codec,
            title: title,
            displayTitle: displayTitle,
            language: "fra",
            isDefault: false,
            isForced: false,
            isHearingImpaired: false,
        )
    }
}
