import Foundation

/// The sidebar's Recent list, which takes the place of window tabs. Files and folders you open line up here,
/// newest on top. Pinned ones sit above and stay; the rest leave overnight, or when there are too many and they
/// are the ones used least lately. Showing an entry from the list keeps it where it is.
public struct RecentTrail: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var path: String
        public var pinned: Bool
        /// When it was last shown (seconds since 1970).
        public var used: Double
    }

    public static let maxEntries = 8
    /// Display order: pinned first, then the most recently opened.
    public private(set) var entries: [Entry] = []

    public init() {}

    public func contains(_ path: String) -> Bool { entries.contains { $0.path == path } }
    private var pinnedCount: Int { entries.prefix { $0.pinned }.count }

    /// Something was opened: it joins at the top (below the pinned ones), or moves there.
    public mutating func opened(_ path: String, now: Double) {
        if let i = entries.firstIndex(where: { $0.path == path }) {
            entries[i].used = now
            if entries[i].pinned { return }
            let entry = entries.remove(at: i)
            entries.insert(entry, at: pinnedCount)
            return
        }
        entries.insert(Entry(path: path, pinned: false, used: now), at: pinnedCount)
        while entries.count > Self.maxEntries,
              let oldest = entries.filter({ !$0.pinned && $0.path != path }).min(by: { $0.used < $1.used }) {
            entries.removeAll { $0.path == oldest.path }
        }
    }

    /// Shown by clicking it in the list: used now, but the row stays under the pointer.
    public mutating func touched(_ path: String, now: Double) {
        if let i = entries.firstIndex(where: { $0.path == path }) { entries[i].used = now }
    }

    public mutating func setPinned(_ path: String, _ pinned: Bool) {
        guard let i = entries.firstIndex(where: { $0.path == path }), entries[i].pinned != pinned else { return }
        var entry = entries.remove(at: i)
        entry.pinned = pinned
        entries.insert(entry, at: pinnedCount)
    }

    /// Removes an entry and returns the one to show instead (the next, else the previous).
    @discardableResult
    public mutating func remove(_ path: String) -> String? {
        guard let i = entries.firstIndex(where: { $0.path == path }) else { return nil }
        entries.remove(at: i)
        return entries.isEmpty ? nil : entries[min(i, entries.count - 1)].path
    }

    /// The entry `delta` steps from `path`, wrapping around (⌃Tab).
    public func neighbor(of path: String?, by delta: Int) -> String? {
        guard !entries.isEmpty else { return nil }
        guard let path, let i = entries.firstIndex(where: { $0.path == path }) else { return entries[delta > 0 ? 0 : entries.count - 1].path }
        return entries[((i + delta) % entries.count + entries.count) % entries.count].path
    }

    /// Follows a rename or move, including for entries inside a moved folder.
    public mutating func moved(from old: String, to new: String) {
        for i in entries.indices {
            if entries[i].path == old { entries[i].path = new }
            else if entries[i].path.hasPrefix(old + "/") { entries[i].path = new + entries[i].path.dropFirst(old.count) }
        }
        var seen = Set<String>()
        entries.removeAll { !seen.insert($0.path).inserted }
    }

    /// Drops what no longer exists and, after a day change, what wasn't pinned or used today.
    public mutating func tidy(startOfToday: Double, exists: (String) -> Bool) {
        entries.removeAll { (!$0.pinned && $0.used < startOfToday) || !exists($0.path) }
    }
}
