import Foundation

extension TimeInterval {
    func mediaDurationText() -> String {
        Duration.seconds(Int(self / 60) * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}
