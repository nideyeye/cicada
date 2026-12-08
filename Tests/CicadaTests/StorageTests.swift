import Foundation
import Testing
@testable import Cicada

@MainActor @Suite struct StorageTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("cicada-storage-\(UUID().uuidString)", isDirectory: true)
    let caches = FileManager.default.temporaryDirectory.appendingPathComponent("cicada-storage-cache-\(UUID().uuidString)", isDirectory: true)

    func write(_ url: URL, _ bytes: Int) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: Data(count: bytes))
    }

    func session(_ id: String, lines: Int = 1, files: [String]) -> URL {
        let dir = root.appendingPathComponent(id, isDirectory: true)
        write(dir.appendingPathComponent("session.json"), 100 + lines)
        for f in files { write(dir.appendingPathComponent(f), 1000) }
        return dir
    }

    @Test func countsMeetingsButNotCache() {
        write(caches.appendingPathComponent("Cache.db"), 500)
        session("20261201-120000", files: ["system.m4a"])
        session("20261202-120000", files: ["system.m4a", "mic.m4a"])
        let r = StorageScan.scan(support: root, sessions: root, caches: caches, liveID: nil)
        #expect(r.recordsBytes == 1101 + 2101)
        #expect(r.cacheBytes == 500)
        #expect(r.totalBytes == r.recordsBytes + r.cacheBytes)
    }

    @Test func listsClearableRuntimeData() {
        session("20261201-120000", files: ["system.m4a", "metrics.jsonl", "session.before-retranscribe-2026-12-01.json"])
        session("20261202-120000", files: ["system.m4a"])
        write(root.appendingPathComponent("20261203-120000").appendingPathComponent("system.aac"), 1000)
        let r = StorageScan.scan(support: root, sessions: root, caches: caches, liveID: nil)
        #expect(r.cacheItems.count == 3)
        #expect(r.cacheBytes == 3000)
    }

    @Test func neverTouchesTheLiveSession() {
        session("20261201-120000", files: [])
        let live = root.appendingPathComponent("20261202-130000", isDirectory: true)
        write(live.appendingPathComponent("system.aac"), 4000)
        let r = StorageScan.scan(support: root, sessions: root, caches: caches, liveID: "20261202-130000")
        #expect(r.cacheItems.isEmpty)
    }

    @Test func monitorsClearWithoutTouchingRecords() async throws {
        let sessions = root.appendingPathComponent("Sessions", isDirectory: true)
        let store = SessionStore(root: sessions)
        write(sessions.appendingPathComponent("20261201-120000").appendingPathComponent("session.json"), 101)
        write(sessions.appendingPathComponent("20261201-120000").appendingPathComponent("system.m4a"), 1000)
        write(sessions.appendingPathComponent("20261201-120000").appendingPathComponent("metrics.jsonl"), 1000)
        write(caches.appendingPathComponent("Cache.db"), 500)
        let m = StorageMonitor(store: store, cachesURL: caches)
        m.refresh()
        try await Task.sleep(for: .milliseconds(300))
        guard let r = m.report else {
            #expect(Bool(false), "no report")
            return
        }
        #expect(r.cacheItems.count == 2)
        let before = r.recordsBytes
        m.clearCache()
        try await Task.sleep(for: .milliseconds(300))
        #expect(FileManager.default.fileExists(atPath: sessions.appendingPathComponent("20261201-120000/system.m4a").path))
        #expect(!FileManager.default.fileExists(atPath: sessions.appendingPathComponent("20261201-120000/metrics.jsonl").path))
        #expect(!FileManager.default.fileExists(atPath: caches.appendingPathComponent("Cache.db").path))
        #expect(m.report?.cacheBytes == 0)
        #expect(m.report?.recordsBytes == before - 1000)
        #expect(m.phase == .done)
        try await Task.sleep(for: .seconds(2.2))
        #expect(m.phase == .idle)
    }
}
