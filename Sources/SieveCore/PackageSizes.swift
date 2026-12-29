import Darwin
import Foundation

/// Sizes of packages (.app, .bundle, …). The file system only knows the size of single files, so a package has to be
/// added up. That happens off the main thread, once per package, and the result is remembered while Sieve runs.
public final class PackageSizes: @unchecked Sendable {
    public static let shared = PackageSizes()
    /// Posted on the main thread, in batches. The object is a `Set<String>` of paths, and `userInfo["idle"]` is true
    /// when nothing is left to measure: the moment to sort or filter by size again, once instead of per package.
    public static let didChange = Notification.Name("SievePackageSizesDidChange")

    private struct Known { let size: Int64?; let modified: Int64; let at: Date }
    private let lock = NSLock()
    private var known: [String: Known] = [:]
    private var pending = Set<String>()
    /// A package's own date doesn't change when a file deep inside does, so sizes are checked again after a while.
    private static let lifetime: TimeInterval = 600
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.qualityOfService = .utility
        q.maxConcurrentOperationCount = 4
        return q
    }()

    // Only touched on the main thread.
    private var batch = Set<String>()
    private var flushScheduled = false
    private var changedSinceIdle = false

    /// The size if it has been measured. Never blocks on the disk.
    public func size(of path: String) -> Int64? { lock.lock(); defer { lock.unlock() }; return known[path]?.size }

    /// Measures the package in the background unless its size is known and recent.
    public func request(_ path: String, modified: Double) {
        let stamp = Int64(modified)
        lock.lock()
        defer { lock.unlock() }
        if pending.contains(path) { return }
        if let k = known[path], k.modified == stamp, Date().timeIntervalSince(k.at) < Self.lifetime { return }
        pending.insert(path)
        queue.addOperation { [weak self] in
            let size = Self.measure(path)
            DispatchQueue.main.async { self?.finish(path, Known(size: size, modified: stamp, at: Date())) }
        }
    }

    /// Asks for every package in `items` when the order or a filter depends on sizes.
    public func request(_ items: [FileItem], for rule: SortRule, _ filter: FilterOptions) {
        guard rule.key == .size || filter.size != .any else { return }
        for item in items where item.isPackage { request(item.path, modified: item.modified) }
    }

    /// Sizes only change here, on the main thread, so a sort running there sees the same value throughout.
    private func finish(_ path: String, _ result: Known) {
        lock.lock()
        let changed = known[path]?.size != result.size
        known[path] = result
        pending.remove(path)
        let idle = pending.isEmpty
        lock.unlock()
        if changed { batch.insert(path); changedSinceIdle = true }
        if idle {
            if changedSinceIdle { flush(idle: true) }
        } else if changed, !flushScheduled {
            flushScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self else { return }
                self.flushScheduled = false
                if !self.batch.isEmpty { self.flush(idle: false) }
            }
        }
    }

    private func flush(idle: Bool) {
        let paths = batch
        batch = []
        if idle { changedSinceIdle = false }
        NotificationCenter.default.post(name: Self.didChange, object: paths, userInfo: ["idle": idle])
    }

    /// Looking inside these makes macOS ask for access to photos and media, which a size column is not worth.
    private static let offLimits: Set<String> = ["photoslibrary", "musiclibrary", "tvlibrary"]
    /// SF_DATALESS: the contents are only in iCloud, and listing them would download them.
    private static let dataless: UInt32 = 0x4000_0000

    /// Adds up all files below `path`; nil when it can't be read. Links are not followed.
    public static func measure(_ path: String) -> Int64? {
        if offLimits.contains(FileCategory.pathExtension(of: (path as NSString).lastPathComponent)) { return nil }
        var st = stat()
        guard lstat(path, &st) == 0, st.st_flags & dataless == 0 else { return nil }
        var total: Int64 = 0
        var folders = [path]
        while let folder = folders.popLast() {
            do {
                try DirectoryReader.scan(folder) { raw in
                    switch raw.type {
                    case .file: total += raw.size
                    case .directory where raw.flags & dataless == 0: folders.append(folder + "/" + String(decoding: raw.name, as: UTF8.self))
                    default: break
                    }
                }
            } catch { if folder == path { return nil } }
        }
        return total
    }
}
