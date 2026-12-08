import CoreAudio
import Foundation
import Testing
@testable import Cicada

@Suite struct AudioProcessTests {
    private func app(_ pid: pid_t) -> AudibleApp {
        AudibleApp(objectID: AudioObjectID(pid + 1), pid: pid, name: "a\(pid)", icon: nil)
    }

    @Test func unseenAudibleCountsAsNewest() {
        let now = Date()
        let best = AudioProcesses.mostRecent([app(1), app(2)], seen: [1: now.addingTimeInterval(-30)], now: now)
        #expect(best?.pid == 2)
    }

    @Test func picksMostRecentlySeen() {
        let now = Date()
        let seen: [pid_t: Date] = [1: now.addingTimeInterval(-60), 2: now.addingTimeInterval(-10)]
        #expect(AudioProcesses.mostRecent([app(1), app(2)], seen: seen, now: now)?.pid == 2)
    }

    @Test func noneMeansGlobal() {
        #expect(AudioProcesses.mostRecent([], seen: [:], now: Date()) == nil)
    }
}
