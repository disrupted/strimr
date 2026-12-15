import Foundation
import Observation

enum HomeHeroMode {
    /// The hero fills the screen with the featured titles.
    case showcase
    /// Focus is in the rows and the hero follows the focused card.
    case browsing
}

@Observable
final class HomeHeroState {
    private(set) var mode = HomeHeroMode.showcase
    private(set) var slides: [HomeHeroSlide] = []
    private(set) var currentSlideID: MediaIdentity?

    var currentIndex: Int {
        currentSlideID.flatMap { id in slides.firstIndex { $0.id == id } } ?? 0
    }

    var currentSlide: HomeHeroSlide? {
        slides.isEmpty ? nil : slides[currentIndex]
    }

    var showcasedSlide: HomeHeroSlide? {
        mode == .showcase ? currentSlide : nil
    }

    var nextSlide: HomeHeroSlide? {
        slides.count > 1 ? slides[(currentIndex + 1) % slides.count] : nil
    }

    func setSlides(_ slides: [HomeHeroSlide]) {
        guard slides != self.slides else { return }
        self.slides = slides
        if let currentSlideID, !slides.contains(where: { $0.id == currentSlideID }) {
            self.currentSlideID = slides.first?.id
        }
        if slides.isEmpty {
            mode = .browsing
        }
    }

    func showSlide(at index: Int) {
        guard !slides.isEmpty else { return }
        currentSlideID = slides[(index % slides.count + slides.count) % slides.count].id
    }

    func setMode(_ mode: HomeHeroMode) {
        guard self.mode != mode, mode == .browsing || !slides.isEmpty else { return }
        self.mode = mode
    }

    /// What the hero shows while browsing: the focused card, or the first card until one has taken focus.
    static func browsingMedia(among items: [MediaItem], focused: MediaItem?) -> MediaItem? {
        if let focused, items.contains(where: { $0.id == focused.id }) {
            return focused
        }
        return items.first
    }
}
