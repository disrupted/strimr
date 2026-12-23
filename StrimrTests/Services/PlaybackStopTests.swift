@testable import Strimr
import Testing

@MainActor
struct PlaybackStopTests {
    @Test func `waits until the stop is reported`() async {
        let services = MediaServices.fake()
        var isReported = false
        services.trackPlaybackStop(Task {
            try? await Task.sleep(for: .milliseconds(100))
            isReported = true
        })

        await services.waitForPlaybackStop()

        #expect(isReported)
    }

    @Test func `gives up on a server that does not answer`() async {
        let services = MediaServices.fake()
        let report = Task<Void, Never> { try? await Task.sleep(for: .seconds(60)) }
        services.trackPlaybackStop(report)

        let duration = await ContinuousClock().measure { await services.waitForPlaybackStop() }

        #expect(duration < .seconds(10))
        report.cancel()
    }
}
