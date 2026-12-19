import Foundation
@testable import Strimr
import Testing

struct PlexChapterTests {
    @Test func `decodes chapters of an item shared individually, which have no filter`() throws {
        let response = try Fixtures.decode(PlexItemMediaContainer.self, from: "plex-shared-episode")
        let item = try #require(response.mediaContainer.metadata?.first)

        #expect(item.chapters?.count == 5)
        #expect(item.chapters?.allSatisfy(\.isValid) == true)
        #expect(item.chapters?.first?.tag == "Chapter 1")
    }

    @Test(arguments: [
        ("Opening Credits", "Opening Credits"),
        ("  The Heist ", "The Heist"),
        ("Chapter 1", nil),
        ("chapter 07", nil),
        ("Kapitel 3", nil),
        ("12", nil),
        ("", nil),
    ])
    func `names only chapters with a real title`(title: String, name: String?) {
        let chapter = MediaChapter(
            id: "c",
            title: title,
            index: 1,
            startTime: 0,
            endTime: 10,
            image: nil,
            thumbPath: nil,
        )
        #expect(chapter.name == name)
    }
}
