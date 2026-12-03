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
