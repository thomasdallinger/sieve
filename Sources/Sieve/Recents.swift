import AppKit
import SieveCore

/// The one Recent list all windows share: what was opened today, saved between launches.
final class Recents {
    static let shared = Recents()
    static let didChange = Notification.Name("SieveRecentsDidChange")
    private static let key = "recentTrail"

    private(set) var trail: RecentTrail {
        didSet {
            guard trail != oldValue else { return }
            UserDefaults.standard.set(try? JSONEncoder().encode(trail), forKey: Self.key)
            if trail.entries.map({ "\($0.path)\($0.pinned)" }) != oldValue.entries.map({ "\($0.path)\($0.pinned)" }) {
                NotificationCenter.default.post(name: Self.didChange, object: self)
            }
        }
    }

    private init() {
        trail = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(RecentTrail.self, from: $0) } ?? RecentTrail()
        tidy()
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in self?.tidy() }
    }

    private var now: Double { Date().timeIntervalSince1970 }

    func opened(_ path: String) {
        // Pinned places are in the sidebar already.
        guard path != "/", !Preferences.shared.favorites.contains(path) else { return }
        trail.opened(path, now: now)
    }
    func touched(_ path: String) { trail.touched(path, now: now) }
    func setPinned(_ path: String, _ pinned: Bool) { trail.setPinned(path, pinned) }
    @discardableResult func remove(_ path: String) -> String? { trail.remove(path) }
    func moved(from old: String, to new: String) { trail.moved(from: old, to: new) }
    func tidy() {
        trail.tidy(startOfToday: Calendar.current.startOfDay(for: Date()).timeIntervalSince1970) { FileManager.default.fileExists(atPath: $0) }
    }
}
