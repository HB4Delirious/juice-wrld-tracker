import SwiftUI

/// A song you can play: its era sticker, title and era. Pressing it plays the list from here.
struct SongRow: View {
    let song: Int
    let action: () -> Void
    @EnvironmentObject private var store: TVStore
    var body: some View {
        let s = store.catalog[song]
        Button(action: action) {
            HStack(spacing: 24) {
                Artwork(song: song, side: 76)
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.name).font(JT.body(30, .semibold)).lineLimit(1)
                    Text(Engine.eraName(s)).font(JT.body(22)).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                NowPlayingBars(song: song)
                if store.plays(song) > 0 { Text("\(store.plays(song)) plays").font(JT.body(22)).foregroundColor(.secondary) }
            }
            .padding(.vertical, 6)
        }
    }
}

// MARK: - Playlists

struct PlaylistsScreen: View {
    @EnvironmentObject private var store: TVStore
    @State private var open: Int?

    var body: some View {
        Screen(title: open.map { store.playlists.indices.contains($0) ? store.playlists[$0].title : "Playlists" } ?? "Playlists") {
            if let p = open, store.playlists.indices.contains(p) {
                let songs = store.playlists[p].songs
                HStack(spacing: 30) {
                    Mosaic(songs: Array(songs.prefix(4)), side: 130)
                    Button { open = nil } label: { Label("All playlists", systemImage: "chevron.left") }
                    Button { TVPlayer.shared.play(songs) } label: { Label("Play", systemImage: "play.fill") }
                    Button { TVPlayer.shared.play(songs.shuffled()) } label: { Label("Shuffle", systemImage: "shuffle") }
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(songs.enumerated()), id: \.offset) { n, i in SongRow(song: i) { TVPlayer.shared.play(songs, at: n) } }
                    }
                    .padding(30)
                }
            } else if store.playlists.isEmpty {
                EmptyState(image: "jt-sticker4", text: "No playlists with Juice WRLD songs on your Plex server yet. Make one in Plex and it shows up here.")
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 50), count: 4), spacing: 50) {
                        ForEach(store.playlists.indices, id: \.self) { p in
                            Button { open = p } label: {
                                VStack(spacing: 14) {
                                    Mosaic(songs: Array(store.playlists[p].songs.prefix(4)), side: 260)
                                    Text(store.playlists[p].title).font(JT.body(28, .semibold)).lineLimit(1)
                                    Text("\(store.playlists[p].songs.count) song\(store.playlists[p].songs.count == 1 ? "" : "s")").font(JT.body(22)).foregroundColor(.secondary)
                                }
                                .padding(30).frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(40)
                }
            }
        }
    }
}

// MARK: - Search

/// Type a name to find your songs; before you type, your most played. Press a song to play from it.
struct SearchScreen: View {
    @EnvironmentObject private var store: TVStore
    @State private var query = ""
    @StateObject private var lyrics = LyricSearch()

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let songs = q.isEmpty ? Array(store.ownedSorted.sorted { store.plays($0) > store.plays($1) }.prefix(24))
                              : store.ownedSorted.filter { store.catalog[$0].name.localizedStandardContains(q) || Engine.eraName(store.catalog[$0]).localizedStandardContains(q) }
        NavigationStack {
            ZStack {
                SkyBackground()
                if store.trackFor.isEmpty {
                    EmptyState(image: "jt-sticker2", text: "Sign in to Plex in Settings and your songs show up here to search.")
                } else if songs.isEmpty && lyrics.hits.isEmpty {
                    EmptyState(image: "jt-sticker3", text: "No songs match \u{201C}\(q)\u{201D}.")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 30) {
                            if !songs.isEmpty || q.isEmpty {
                                Text(q.isEmpty ? "Your most played" : "\(songs.count) song\(songs.count == 1 ? "" : "s")").font(JT.marker(40)).foregroundColor(JT.mist)
                            }
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 44), count: 6), spacing: 50) {
                                ForEach(Array(songs.enumerated()), id: \.element) { n, i in
                                    Button { TVPlayer.shared.play(songs, at: n) } label: {
                                        VStack(alignment: .leading, spacing: 10) {
                                            Artwork(song: i, side: 240, radius: 0)
                                                .overlay(alignment: .bottomTrailing) { NowPlayingBars(song: i, color: .white).padding(14) }
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(store.catalog[i].name).font(JT.body(24, .semibold)).lineLimit(1)
                                                Text(Engine.eraName(store.catalog[i])).font(JT.body(19)).foregroundColor(.secondary).lineLimit(1)
                                            }
                                            .padding(.horizontal, 14).padding(.bottom, 12)
                                        }
                                        .frame(width: 240)
                                    }
                                    .buttonStyle(.card)
                                }
                            }
                            LyricResults(hits: q.isEmpty ? [] : lyrics.hits)
                        }
                        .padding(.horizontal, 80).padding(.top, 50).padding(.bottom, 30)
                    }
                }
            }
            .searchable(text: $query, prompt: "Song, era or a line from it")
            .task(id: query) { await lyrics.run(query, store: store) }
        }
    }
}
