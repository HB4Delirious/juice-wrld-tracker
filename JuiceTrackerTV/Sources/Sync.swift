import SwiftUI

// Sync on the TV and iPhone (docs/link.md): your tier lists stay the same here and on your Mac, PC and phone. The wishlist, notes
// and ratings aren't shown on the TV; it keeps them and passes them on. The games stay per device (the TV's Heardle
// and Wordle pick from your Plex songs, so their daily rounds aren't the computer's).

/// A tier list, as the Mac keeps it: song ids in five rows, S to D.
struct TierList: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name = "My tier list"
    var era = ""                                     // "" means all eras (the TV shows all your songs)
    var rows: [[String]] = Array(repeating: [], count: 5)
}

@MainActor enum TVSync {
    static let listsKey = "tierLists"

    static func start() {
        migrateOldTiers()
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        SyncStore.shared.start(file: dir.appendingPathComponent("sync.json"), scope: ["tierList/"], read: {
            var out: [String: Any] = [:]
            for list in rawLists() { if let id = list["id"] as? String { out["tierList/\(id)"] = list } }
            return out
        }, write: { changes in
            var lists = rawLists()
            for (key, value) in changes {
                let id = String(key.dropFirst("tierList/".count))
                lists.removeAll { $0["id"] as? String == id }
                if let list = Engine.cleanTierList(value, id: id) { lists.append(list) }
            }
            if let data = try? JSONSerialization.data(withJSONObject: lists) { UserDefaults.standard.set(String(decoding: data, as: UTF8.self), forKey: listsKey) }
        })
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SyncStore.shared.changed() }
        }
        TVRemote.shared.start()
        #if os(tvOS)
        DeviceLink.shared.start(kind: "tv", name: UIDevice.current.name)
        #else
        DeviceLink.shared.start(kind: "phone", name: UIDevice.current.name)
        #endif
    }

    private static func rawLists() -> [[String: Any]] {
        UserDefaults.standard.string(forKey: listsKey).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [[String: Any]] } ?? []
    }

    /// The TV's first tier list was one map (song id → tier); it becomes a list like the Mac's.
    private static func migrateOldTiers() {
        let d = UserDefaults.standard
        guard d.string(forKey: listsKey) == nil, let old = d.string(forKey: "tiers"),
              let placed = try? JSONDecoder().decode([String: String].self, from: Data(old.utf8)), !placed.isEmpty else { return }
        var list = TierList(name: "Apple TV tier list")
        for (id, tier) in placed.sorted(by: { $0.key < $1.key }) { if let n = ["S", "A", "B", "C", "D"].firstIndex(of: tier) { list.rows[n].append(id) } }
        if let data = try? JSONEncoder().encode([list]) { d.set(String(decoding: data, as: UTF8.self), forKey: listsKey) }
        d.removeObject(forKey: "tiers")
    }
}
