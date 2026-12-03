import Foundation
import SwiftUI

/// The catalog from juicewrldapi.com, your Plex music matched to it (the same matcher as the Mac app), and playlists.
@MainActor final class TVStore: ObservableObject {
    static let shared = TVStore()

    @Published var catalog: [EngineSong] = [] { didSet { derive() } }
    @Published var eras: [String: EraInfo] = [:]
    @Published var images: [String: String] = [:]   // song id → the site's image_url
    @Published var trackFor: [Int: Plex.Track] = [:] { didSet { derive() } }  // song index → the Plex track that plays it
    @Published var songOf: [String: Int] = [:]         // Plex track key → song index
    @Published var playCount: [Int: Int] = [:]         // song index → plays of all its tracks
    // Worked out once when the catalog or library changes, not on every screen update.
    @Published private(set) var ownedSorted: [Int] = []
    @Published private(set) var heardlePool: [Int] = []                       // your songs, one per title
    @Published private(set) var wordlePool: [(word: String, song: Int)] = []  // titles that make a puzzle
    @Published var playlists: [(title: String, songs: [Int])] = []
    @Published var status = ""
    @Published var busy = false

    var owned: Set<Int> { Set(trackFor.keys) }

    private func derive() {
        let names = catalog.map { Engine.normalize($0.name) }
        ownedSorted = trackFor.keys.filter { $0 < catalog.count }.sorted { catalog[$0].name.localizedCompare(catalog[$1].name) == .orderedAscending }
        var seen = Set<String>()
        heardlePool = ownedSorted.filter { seen.insert(names[$0]).inserted }.sorted { names[$0] < names[$1] }
        var words = Set<String>(), pool: [(String, Int)] = []
        for (i, s) in catalog.enumerated() { if let w = Engine.wordleWord(s.name), words.insert(w).inserted { pool.append((w, i)) } }
        wordlePool = pool.sorted { $0.0 < $1.0 }
    }

    private struct Cached: Codable { var songs: [EngineSong]; var eras: [String: EraInfo]; var images: [String: String]?; var at: Date }
    private var cacheURL: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("catalog.json") }

    /// Catalog from the cache (refreshed when a day old), then the Plex library.
    func load() async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        let cached = (try? Data(contentsOf: cacheURL)).flatMap { try? JSONDecoder().decode(Cached.self, from: $0) }
        if let cached { catalog = cached.songs; eras = cached.eras; images = cached.images ?? [:] }
        if cached?.images == nil || Date().timeIntervalSince(cached!.at) > 86400 { // a cache from before artwork is refreshed
            status = "Loading the catalog…"
            do {
                let fresh = try await Engine.fetchCatalog { [weak self] got, total in
                    Task { @MainActor in self?.status = "Loading the catalog… \(got)\(total.map { " of \($0)" } ?? "")" }
                }
                var pictures: [String: String] = [:]
                for r in fresh.raw { if let path = r["image_url"] as? String, !path.isEmpty { pictures[Engine.cleanSong(r).id] = path } }
                catalog = fresh.songs; eras = fresh.eras; images = pictures
                try? JSONEncoder().encode(Cached(songs: fresh.songs, eras: fresh.eras, images: pictures, at: Date())).write(to: cacheURL)
            } catch {
                if catalog.isEmpty { status = "Couldn't load the catalog: \(error.localizedDescription)"; return }
            }
        }
        #if DEBUG
        // Simulator screenshots without Plex: launch with -demo for a pretend library of every 4th song (no audio).
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            trackFor = Dictionary(uniqueKeysWithValues: stride(from: 0, to: catalog.count, by: 4).map { i in
                (i, Plex.Track(key: "\(i)", title: catalog[i].name, artist: "Juice WRLD", file: "", part: "", thumb: "", plays: i % 7 * 3, lastPlayed: 0, seconds: 180))
            })
            playCount = trackFor.mapValues(\.plays); status = ""
            TVPlayer.shared.play(Array(ownedSorted.dropFirst(40)))
            playlists = [("Late night", Array(ownedSorted.prefix(20))), ("999 forever", Array(ownedSorted.dropFirst(300).prefix(30))), ("One song", [ownedSorted[500]])]
            return
        }
        #endif
        await loadLibrary()
    }

    func loadLibrary() async {
        guard Plex.signedIn, !catalog.isEmpty else { status = Plex.signedIn ? status : "Sign in to Plex in Settings to play your music."; return }
        status = "Reading your Plex library…"
        do {
            let tracks = try await Plex.tracks()
            let byKey = Dictionary(tracks.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            let found = Engine.matchServer(catalog: catalog, tracks: tracks.map { ($0.key, $0.title, $0.artist, $0.file, $0.plays) })
            var songOf: [String: Int] = [:]
            for (i, f) in found { for k in f.keys { songOf[k] = i } }
            playCount = found.mapValues(\.plays); self.songOf = songOf
            trackFor = found.compactMapValues { $0.keys.first.flatMap { byKey[$0] } }
            playlists = try await Plex.playlists().map { p in (p.title, p.keys.compactMap { songOf[$0] }) }.filter { !$0.songs.isEmpty }
            status = ""
        } catch {
            status = error.localizedDescription
        }
    }

    /// A song's artwork: the album art in your Plex library, else the site's picture (mostly the era's cover).
    func art(_ i: Int) -> URL? {
        guard catalog.indices.contains(i) else { return nil }
        return trackFor[i].flatMap(Plex.artURL) ?? images[catalog[i].id].flatMap(Engine.imageURL)
    }

    /// Total plays of a song across its Plex tracks.
    func plays(_ i: Int) -> Int { playCount[i] ?? 0 }

    // MARK: Song details (lyrics, cover) from the site, kept for the session

    struct Details { var lyrics: [Engine.LrcLine] }
    private var details: [String: Details] = [:]
    func details(_ i: Int) async -> Details {
        let id = catalog[i].id
        if let d = details[id] { return d }
        if let url = URL(string: Engine.api + id + "/"), let (data, _) = try? await URLSession.shared.data(from: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let out = Details(lyrics: Engine.parseLrc(json["synced_lyrics"] as? String ?? ""))
            details[id] = out // only kept when it loaded, so a Wi-Fi blip doesn't hide the lyrics all session
            return out
        }
        return Details(lyrics: [])
    }
}
