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
    enum Phase: Equatable { case idle, clearing, done }

    @Published private(set) var report: StorageScan.Report?
    @Published private(set) var phase: Phase = .idle
    private let store: SessionStore
    private let cachesURL: URL
    private let queue = DispatchQueue(label: "com.wquguru.cicada.storage", qos: .utility)
    private var scanWork: DispatchWorkItem?
    private var announceDone = false

    init(store: SessionStore, cachesURL: URL? = nil) {
        self.store = store
        self.cachesURL = cachesURL ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    func refresh(done: Bool = false) {
        if done { announceDone = true }
        let support = store.root.deletingLastPathComponent()
        let sessions = store.root
        let caches = cachesURL
        let live = store.liveID
        scanWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            let r = StorageScan.scan(support: support, sessions: sessions, caches: caches, liveID: live)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.publish(r) } }
        }
        scanWork = work
        queue.async(execute: work)
    }

    private func publish(_ r: StorageScan.Report) {
        report = r
        guard announceDone else { return }
        announceDone = false
        phase = .done
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            self?.phase = .idle
        }
    }

    func clearCache() {
        guard phase == .idle, let items = report?.cacheItems, !items.isEmpty else { return }
        phase = .clearing
        URLCache.shared.removeAllCachedResponses()
        let livePath = store.liveID.map { store.folder($0).path }
        scanWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            for f in items where livePath.map({ !f.path.hasPrefix($0) }) ?? true {
                try? FileManager.default.removeItem(at: f)
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.refresh(done: true) } }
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
                button
            }
        }
        .animation(.easeOut(duration: 0.2), value: storage.phase)
        .animation(.easeOut(duration: 0.2), value: storage.report)
        .onAppear { storage.refresh() }
    }

    @ViewBuilder private var button: some View {
        switch storage.phase {
        case .clearing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small).tint(Palette.secondary)
                Text(L("正在清除")).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.secondary)
            }.padding(.horizontal, 12).frame(height: 28)
        case .done:
            HStack(spacing: 5) {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                Text(L("已清除")).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Palette.ok)
            .padding(.horizontal, 12).frame(height: 28)
        case .idle:
            SoftButton(L("清除"), dark: hasCache) { storage.clearCache() }
                .opacity(hasCache ? 1 : 0.45)
                .disabled(!hasCache)
        }
    }

    private var total: String {
        guard let r = storage.report else { return "—" }
        return StorageScan.bytes(r.totalBytes)
    }

    private var breakdown: String? {
        guard let r = storage.report else { return nil }
        return L("会议记录 \(StorageScan.bytes(r.recordsBytes)) · 可清除 \(StorageScan.bytes(r.cacheBytes))")
    }

    private var hasCache: Bool { (storage.report?.cacheBytes ?? 0) > 0 }
}
