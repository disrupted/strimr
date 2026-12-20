import Foundation

extension DVRRecordingRule {
    var modeTitle: LocalizedStringResource {
        isSeries ? "livetv.recording.rule.series" : "livetv.recording.rule.episode"
    }
}
