import UIKit

extension StatusBadge {
    init?(seerr status: SeerrMediaStatus, isDownloading: Bool) {
        switch status {
        case .available:
            self.init(symbol: "checkmark.circle.fill", color: .systemGreen, key: "seerr.media.availability.available")
        case .partiallyAvailable:
            self.init(
                symbol: "minus.circle.fill", color: .systemGreen, key: "seerr.media.availability.partiallyAvailable",
            )
        case .processing where isDownloading:
            self.init(
                symbol: "arrow.triangle.2.circlepath.circle.fill",
                color: .systemYellow,
                key: "seerr.media.availability.processing",
            )
        case .processing:
            self.init(symbol: "clock.fill", color: .systemYellow, key: "seerr.media.availability.requested")
        case .pending:
            self.init(symbol: "clock.fill", color: .systemYellow, key: "seerr.media.availability.pending")
        case .blacklisted, .deleted:
            self.init(symbol: "xmark.octagon.fill", color: .systemRed, key: "seerr.media.availability.unavailable")
        case .unknown:
            return nil
        }
    }

    init?(seerr badge: SeerrSeasonAvailabilityBadge, isDownloading: Bool) {
        switch badge {
        case let .media(status):
            self.init(seerr: status, isDownloading: isDownloading)
        case .request(.pending):
            self.init(seerr: .pending, isDownloading: false)
        case .request(.approved):
            self.init(symbol: "paperplane.fill", color: .systemBlue, key: "seerr.media.availability.requested")
        case .request(.declined), .request(.failed), .request(.completed):
            return nil
        }
    }

    init(seerr status: SeerrRequestDisplayStatus) {
        let (symbol, color): (String, UIColor) = switch status {
        case .pending: ("clock.fill", .systemOrange)
        case .declined, .failed, .blacklisted, .deleted: ("xmark.circle.fill", .systemRed)
        case .requested: ("tray.and.arrow.down.fill", .systemIndigo)
        case .processing: ("arrow.triangle.2.circlepath.circle.fill", .systemIndigo)
        case .partiallyAvailable: ("minus.circle.fill", .systemGreen)
        case .available: ("checkmark.circle.fill", .systemGreen)
        }
        var text = String(localized: String.LocalizationValue(status.labelKey))
        if case let .processing(progress?) = status {
            text += " \(progress.formatted(.percent.precision(.fractionLength(0))))"
        }
        self.init(symbol: symbol, color: color, text: text)
    }

    private init(symbol: String, color: UIColor, key: String) {
        self.init(symbol: symbol, color: color, text: String(localized: String.LocalizationValue(key)))
    }
}
