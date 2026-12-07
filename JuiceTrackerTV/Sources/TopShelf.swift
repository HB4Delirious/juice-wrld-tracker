import Foundation
import TVServices

/// Fills the Top Shelf (TopShelf/) and plays what you pick there: juicetracker://play?song=<id> or ?playlist=<title>.
@MainActor enum TopShelf {
    static func write(_ store: TVStore) {
        guard let file = Shelf.file else { return } // no App Group (a build without the entitlement)
        func song(_ i: Int) -> Shelf.Item? {
            let s = store.catalog[i]
            // the site's picture, not Plex art: Plex URLs carry your token and this file sits outside the app
            guard let link = URL(string: "juicetracker://play?song=" + (s.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")) else { return nil }
            return Shelf.Item(title: s.name, image: store.images[s.id].flatMap(Engine.imageURL), link: link)
        }
        let mine = store.trackFor.filter { $0.key < store.catalog.count }
        let recent = mine.filter { $0.value.lastPlayed > 0 }.sorted { $0.value.lastPlayed > $1.value.lastPlayed }.prefix(12).compactMap { song($0.key) }
        let most = mine.keys.filter { store.plays($0) > 0 }.sorted { store.plays($0) > store.plays($1) }.prefix(12).compactMap(song)
        let lists = store.playlists.prefix(12).compactMap { p -> Shelf.Item? in
            guard let link = URL(string: "juicetracker://play?playlist=" + (p.title.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")) else { return nil }
            return Shelf.Item(title: p.title, image: p.songs.first.flatMap { song($0)?.image }, link: link)
        }
        let shelf = Shelf(sections: [.init(title: "Recently played", items: recent), .init(title: "Most played", items: most), .init(title: "Your playlists", items: lists)])
        guard let data = try? JSONEncoder().encode(shelf) else { return }
        try? data.write(to: file, options: .atomic)
        TVTopShelfContentProvider.topShelfContentDidChange()
    }

    /// Plays a Top Shelf pick, once the catalog and library are loaded (a pick can launch the app).
    static func open(_ url: URL) async {
        guard url.scheme == "juicetracker", url.host == "play",
              let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return }
        let store = TVStore.shared
        for _ in 0..<60 where store.catalog.isEmpty || store.busy { try? await Task.sleep(nanoseconds: 500_000_000) }
        if let id = q.first(where: { $0.name == "song" })?.value, let i = store.catalog.firstIndex(where: { $0.id == id }) {
            TVPlayer.shared.play([i])
        } else if let title = q.first(where: { $0.name == "playlist" })?.value, let p = store.playlists.first(where: { $0.title == title }) {
            TVPlayer.shared.play(p.songs)
        }
    }
}
