import Foundation
import Testing
@testable import Cicada

@Suite struct SpeakerTimeTests {
    private func line(_ t: Double, speaker: String = "them", voice: Int? = nil, src: String = "这是足够长的实质内容片段") -> TranscriptLine {
        TranscriptLine(id: "l\(Int(t))-\(voice ?? -1)-\(Int.random(in: 0..<10_000))", t: t, speaker: speaker,
                       src: src, dst: nil, srcLang: "zh-CN", dstLang: "en", voice: voice)
    }

    private func session(_ lines: [TranscriptLine], profiles: [String: String] = [:]) -> Session {
        let refs = profiles.map { ($0.key, VoiceProfileRef(id: UUID(), name: $0.value, similarity: 0.9)) }
        return Session(id: "s", title: "会议 测试", startedAt: Date(), endedAt: nil, lines: lines, hasAudio: false,
                       notes: nil, voiceProfiles: refs.isEmpty ? nil : Dictionary(uniqueKeysWithValues: refs))
    }

    @Test func sumsEachSpeakerFromLineGaps() {
        let s = session([line(0, voice: 1), line(10, voice: 1), line(20, voice: 2), line(30, voice: 2), line(40, voice: 2), line(50, voice: 1)],
                        profiles: ["1": "张三", "2": "李四"])
        let slices = SpeakerLabels.timeSlices(s)
        #expect(slices.map(\.label) == ["李四", "张三"])
        #expect(abs(slices[0].seconds - 30) < 0.001)
        #expect(abs(slices[1].seconds - 20) < 0.001)
    }

    @Test func countsMeAndUnmappedVoicesSeparately() {
        let s = session([line(0, voice: 1), line(15, voice: 2), line(25, speaker: "me"), line(35), line(60, voice: 1)],
                        profiles: ["1": "张三", "2": "李四"])
        let slices = SpeakerLabels.timeSlices(s)
        #expect(slices.map(\.label) == ["张三", "你", "李四", "未识别"])
        #expect(abs(slices[0].seconds - 15) < 0.001)
        #expect(abs(slices[1].seconds - 10) < 0.001)
        #expect(abs(slices[2].seconds - 10) < 0.001)
        #expect(abs(slices[3].seconds - 25) < 0.001)
        #expect(slices[3].kind == .unknown)
    }

    @Test func singleUnknownVoiceCountsAsASpeaker() {
        let s = session([line(0, voice: 1), line(10, voice: 1), line(20, voice: 1), line(30, voice: 1)])
        let slices = SpeakerLabels.timeSlices(s)
        #expect(slices.map(\.label) == ["说话人 1"])
        #expect(slices[0].kind == .speaker(number: 1))
        #expect(abs(slices[0].seconds - 30) < 0.001)
    }

    @Test func tooFewLinesYieldNothing() {
        #expect(SpeakerLabels.timeSlices(session([line(0, voice: 1)])).isEmpty)
        #expect(SpeakerLabels.timeSlices(session([])).isEmpty)
    }
}
