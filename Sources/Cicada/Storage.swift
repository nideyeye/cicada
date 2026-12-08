import Foundation
import SwiftUI

enum StorageScan {
    struct Report: Equatable {
        var totalBytes: Int64 = 0
        var recordsBytes: Int64 = 0
        var cacheBytes: Int64 = 0
        var cacheItems: [URL] = []
    }

    static func scan(support: URL, sessions: URL, caches: URL, liveID: String?) -> Report {
        var r = Report()
        r.totalBytes = size(support) + size(caches)
        r.recordsBytes = size(sessions)
        r.cacheItems = contents(caches)
        for dir in contents(sessions) where isDirectory(dir) && dir.lastPathComponent != liveID {
            if !FileManager.default.fileExists(atPath: dir.appendingPathComponent("session.json").path) {
                r.cacheItems.append(dir)
                continue
            }
            for f in contents(dir) {
                let n = f.lastPathComponent
                if n == "metrics.jsonl" || n.hasPrefix("session.before-retranscribe-") || f.pathExtension == "aac" {
                    r.cacheItems.append(f)
                }
            }
        }
        r.cacheBytes = r.cacheItems.reduce(0) { $0 + size($1) }
        return r
    }

    private static let byteCount = ByteCountFormatter()

    static func bytes(_ n: Int64) -> String {
        byteCount.countStyle = .file
        return byteCount.string(fromByteCount: n)
    }

    private static func contents(_ dir: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
    }

    private static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    static func size(_ url: URL) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if isDir.boolValue {
            return contents(url).reduce(0) { $0 + size($1) }
        }
        let v = try? url.resourceValues(forKeys: [.fileAllocatedSizeKey, .fileSizeKey])
        return Int64(v?.fileSize ?? v?.fileAllocatedSize ?? 0)
    }
}

@MainActor
final class StorageMonitor: ObservableObject {
    @Published private(set) var report: StorageScan.Report?
    private let store: SessionStore
    private let cachesURL: URL
    private let queue = DispatchQueue(label: "com.wquguru.cicada.storage", qos: .utility)
    private var scanWork: DispatchWorkItem?

    init(store: SessionStore, cachesURL: URL? = nil) {
        self.store = store
        self.cachesURL = cachesURL ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    func refresh() {
        let support = store.root.deletingLastPathComponent()
        let sessions = store.root
        let caches = cachesURL
        let live = store.liveID
        scanWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            let r = StorageScan.scan(support: support, sessions: sessions, caches: caches, liveID: live)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.report = r } }
        }
        scanWork = work
        queue.async(execute: work)
    }

    func clearCache() {
        guard let items = report?.cacheItems, !items.isEmpty else { return }
        URLCache.shared.removeAllCachedResponses()
        let livePath = store.liveID.map { store.folder($0).path }
        scanWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            for f in items where livePath.map({ !f.path.hasPrefix($0) }) ?? true {
                try? FileManager.default.removeItem(at: f)
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.refresh() } }
        }
        scanWork = work
        queue.async(execute: work)
    }
}

// MARK: - Settings

struct StorageRows: View {
    @ObservedObject var storage: StorageMonitor

    var body: some View {
        SettingsCard {
            SettingsRow(title: L("占用空间"), detail: breakdown) {
                Text(total).font(.system(size: 13)).foregroundStyle(Palette.secondary).monospacedDigit()
            }
            SettingsRow(title: L("清除缓存"), detail: L("诊断数据、重转写备份和残留录音；会议记录不受影响"), divider: false) {
                SoftButton(L("清除")) { storage.clearCache() }.disabled(clearable)
            }
        }
        .onAppear { storage.refresh() }
    }

    private var total: String {
        guard let r = storage.report else { return "—" }
        return StorageScan.bytes(r.totalBytes)
    }

    private var breakdown: String? {
        guard let r = storage.report else { return nil }
        return L("会议记录 \(StorageScan.bytes(r.recordsBytes)) · 可清除 \(StorageScan.bytes(r.cacheBytes))")
    }

    private var clearable: Bool { storage.report.map { $0.cacheBytes == 0 } ?? true }
}
