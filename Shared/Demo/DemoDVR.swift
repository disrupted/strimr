#if DEBUG
    import Foundation

    /// Enabled with `-DemoLiveTVDVR YES`, so the recording screens can be shown without a tuner.
    @MainActor
    final class DemoDVR: MediaDVRService {
        static var isEnabled: Bool {
            UserDefaults.standard.bool(forKey: "DemoLiveTVDVR")
        }

        private struct Scheduled {
            let id: String
            let program: LiveTVProgram
            let ruleID: String?
        }

        private static let options = [
            DVRRecordingOption(
                id: "startOffset",
                title: "Start recording early",
                summary: "Minutes before the program starts.",
                kind: .integer,
                defaultValue: "2",
            ),
            DVRRecordingOption(
                id: "keep",
                title: "Keep",
                summary: nil,
                kind: .choice([
                    DVRRecordingOptionChoice(id: "all", title: "All episodes"),
                    DVRRecordingOptionChoice(id: "5", title: "5 latest episodes"),
                ]),
                defaultValue: "all",
            ),
            DVRRecordingOption(
                id: "newOnly",
                title: "New episodes only",
                summary: nil,
                kind: .toggle,
                defaultValue: "false",
            ),
        ]

        let supportsCompletedRecordings = true
        let canManageRecordings = true
        let canDeleteRecordings = true
        private var scheduled: [Scheduled] = []
        private var rules: [DVRRecordingRule] = []
        private var nextID = 1

        func upcomingRecordings() async throws -> [DVRRecording] {
            let now = Date()
            return scheduled.filter { $0.program.endDate > now }.map { item in
                DVRRecording(
                    id: item.id,
                    title: item.program.showTitle,
                    channelTitle: nil,
                    startDate: item.program.startDate,
                    endDate: item.program.endDate,
                    status: item.program.isAiring(at: now) ? .recording : .scheduled,
                    programID: item.program.id,
                    playableMedia: nil,
                    errorMessage: nil,
                )
            }
        }

        func recordingRules() async throws -> [DVRRecordingRule] {
            rules
        }

        func completedRecordings() async throws -> [DVRRecording] {
            []
        }

        func recordingTemplate(for program: LiveTVProgram) async throws -> DVRRecordingTemplate {
            let mode = DVRRecordingModeTemplate(options: Self.options, defaultLibraryID: nil)
            return DVRRecordingTemplate(
                programID: program.id, single: mode, series: mode, preferredMode: .single, libraries: [],
            )
        }

        func schedule(_ request: DVRRecordingRequest) async throws {
            var ruleID: String?
            if request.recordsSeries {
                let id = makeID()
                ruleID = id
                rules.append(DVRRecordingRule(
                    id: id,
                    title: request.program.showTitle,
                    isSeries: true,
                    targetLibraryID: nil,
                    targetLibraryTitle: nil,
                    optionValues: request.options,
                    options: Self.options,
                ))
            }
            scheduled.append(Scheduled(id: makeID(), program: request.program, ruleID: ruleID))
        }

        func update(rule: DVRRecordingRule, options: [String: String]) async throws {
            rules = rules.map { current in
                guard current.id == rule.id else { return current }
                return DVRRecordingRule(
                    id: current.id,
                    title: current.title,
                    isSeries: current.isSeries,
                    targetLibraryID: current.targetLibraryID,
                    targetLibraryTitle: current.targetLibraryTitle,
                    optionValues: current.optionValues.merging(options) { _, new in new },
                    options: current.options,
                )
            }
        }

        func cancel(recordingID: String) async throws {
            scheduled.removeAll { $0.id == recordingID }
        }

        func delete(ruleID: String) async throws {
            rules.removeAll { $0.id == ruleID }
            scheduled.removeAll { $0.ruleID == ruleID }
        }

        func deleteCompleted(recordingID _: String) async throws {}

        func reloadGuide() async throws {}

        private func makeID() -> String {
            defer { nextID += 1 }
            return "demo-recording-\(nextID)"
        }
    }
#endif
