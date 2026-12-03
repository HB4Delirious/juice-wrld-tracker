import Foundation
import SwiftUI

/// The catalog from juicewrldapi.com, your Plex music matched to it (the same matcher as the Mac app), and playlists.
@MainActor final class TVStore: ObservableObject {
    static let shared = TVStore()

    @Published var catalog: [EngineSong] = []
    @Published var eras: [String: EraInfo] = [:]
    @Published var trackFor: [Int: Plex.Track] = [:]   // song index → the Plex track that plays it
    @Published var songOf: [String: Int] = [:]         // Plex track key → song index
    @Published var playlists: [(title: String, songs: [Int])] = []
    @Published var status = ""
    @Published var busy = false

    var owned: Set<Int> { Set(trackFor.keys) }
    var ownedSorted: [Int] { trackFor.keys.sorted { catalog[$0].name.localizedCompare(catalog[$1].name) == .orderedAscending } }

    private struct Cached: Codable { var songs: [EngineSong]; var eras: [String: EraInfo]; var at: Date }
    private var cacheURL: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("catalog.json") }

    /// Catalog from the cache (refreshed when a day old), then the Plex library.
    func load() async {
        guard !busy else { return }
        busy = true; defer { busy = false }
        let cached = (try? Data(contentsOf: cacheURL)).flatMap { try? JSONDecoder().decode(Cached.self, from: $0) }
        if let cached { catalog = cached.songs; eras = cached.eras }
        if cached == nil || Date().timeIntervalSince(cached!.at) > 86400 {
            status = "Loading the catalog…"
            do {
                let fresh = try await Engine.fetchCatalog { [weak self] got, total in
                    Task { @MainActor in self?.status = "Loading the catalog… \(got)\(total.map { " of \($0)" } ?? "")" }
                }
                catalog = fresh.songs; eras = fresh.eras
                try? JSONEncoder().encode(Cached(songs: fresh.songs, eras: fresh.eras, at: Date())).write(to: cacheURL)
            } catch {
                if catalog.isEmpty { status = "Couldn't load the catalog: \(error.localizedDescription)"; return }
            }
        }
        await loadLibrary()
    }

    func loadLibrary() async {
        guard Plex.signedIn, !catalog.isEmpty else { status = Plex.signedIn ? status : "Sign in to Plex in Settings to play your music."; return }
        status = "Reading your Plex library…"
        do {
            let tracks = try await Plex.tracks()
            let (byKey, songOf) = Self.match(catalog, tracks)
            trackFor = byKey; self.songOf = songOf
            playlists = try await Plex.playlists().map { p in (p.title, p.keys.compactMap { songOf[$0] }) }.filter { !$0.songs.isEmpty }
            status = ""
        } catch {
            status = error.localizedDescription
        }
    }

    /// Plex tracks matched to catalog songs by title and file name, keeping only Juice WRLD ones. The track played most
    /// stands for a song that has several files.
    nonisolated static func match(_ catalog: [EngineSong], _ tracks: [Plex.Track]) -> ([Int: Plex.Track], [String: Int]) {
        var byKey: [String: Plex.Track] = [:], files: [LibraryFile] = []
        for t in tracks {
            let tags: Tags = ["title": t.title, "artist": t.artist]
            guard Engine.countsAsJuice(path: t.file, tags: tags) else { continue }
            let title = t.title.isEmpty ? Engine.titleFromFilename(t.file) : t.title
            byKey[t.key] = t
            files.append(LibraryFile(path: t.key, ext: Engine.extOf(t.file), tags: tags, title: title, key: Engine.normalize(title),
                                     stem: Engine.stemOf(t.file), fromTags: !t.title.isEmpty, size: 0))
        }
        let m = Engine.match(catalog: catalog, files: files, overrides: [:])
        var trackFor: [Int: Plex.Track] = [:], songOf: [String: Int] = [:]
        for (i, keys) in m.owned {
            let list = keys.compactMap { byKey[$0] }
            if let best = list.max(by: { $0.plays < $1.plays }) { trackFor[i] = best }
            for t in list { songOf[t.key] = i }
        }
        return (trackFor, songOf)
    }

    /// Total plays of a song across its Plex tracks.
    func plays(_ i: Int) -> Int { trackFor[i]?.plays ?? 0 }

    // MARK: Song details (lyrics, cover) from the site, kept for the session

    struct Details { var lyrics: [Engine.LrcLine]; var image: URL? }
    private var details: [String: Details] = [:]
    func details(_ i: Int) async -> Details {
        let id = catalog[i].id
        if let d = details[id] { return d }
        var out = Details(lyrics: [], image: nil)
        if let url = URL(string: Engine.api + id + "/"), let (data, _) = try? await URLSession.shared.data(from: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            out.lyrics = Engine.parseLrc(json["synced_lyrics"] as? String ?? "")
            out.image = (json["image_url"] as? String).flatMap(URL.init(string:))
        }
        details[id] = out
        return out
    }
}
