import SwiftUI

enum LiveTVGuideFilter: Hashable {
    case all
    case favorites
    case category(LiveTVCategory)

    var title: LocalizedStringResource {
        switch self {
        case .all: "livetv.guide.filter.all"
        case .favorites: "livetv.shelf.favorites"
        case let .category(category): category.title
        }
    }
}

enum LiveTVGuideDays {
    static func days(from now: Date = Date(), calendar: Calendar = .current) -> [Date] {
        (0 ..< 7).compactMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now)) }
    }

    static func title(_ day: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) {
            return String(localized: "livetv.guide.today")
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(day, inSameDayAs: tomorrow)
        {
            return String(localized: "livetv.guide.tomorrow")
        }
        return day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }
}
