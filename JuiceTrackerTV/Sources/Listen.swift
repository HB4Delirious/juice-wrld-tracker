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
                Image(eraSticker(s.era, fallback: song)).resizable().scaledToFit().frame(width: 60, height: 60)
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

// MARK: - Player

struct PlayerScreen: View {
    @EnvironmentObject private var store: TVStore
    private let player = TVPlayer.shared

    var body: some View {
        Screen(title: "Player") {
            HStack(alignment: .top, spacing: 70) {
                NowPlaying().frame(width: 720)
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 30) {
                        Button { player.play(store.ownedSorted.shuffled()) } label: { Label("Shuffle all", systemImage: "shuffle") }
                        Button { player.play(store.ownedSorted) } label: { Label("Play A–Z", systemImage: "play.fill") }
                    }
                    .disabled(store.trackFor.isEmpty)
                    let list = store.ownedSorted
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(list, id: \.self) { i in SongRow(song: i) { player.play(list, at: list.firstIndex(of: i) ?? 0) } }
                        }
                        .padding(30)
                    }
                }
            }
        }
    }
}

/// The song playing, its controls and lyrics: the only part redrawn as the song plays.
private struct NowPlaying: View {
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    @State private var details: TVStore.Details?

    var body: some View {
        content.task(id: player.current) { details = nil; if let i = player.current { details = await store.details(i) } }
    }

    @ViewBuilder private var content: some View {
        if let i = player.current {
            let s = store.catalog[i]
            VStack(alignment: .leading, spacing: 22) {
                AsyncImage(url: details?.image ?? store.trackFor[i].flatMap(Plex.artURL)) { img in img.resizable().scaledToFill() } placeholder: {
                    Image(eraSticker(s.era, fallback: i)).resizable().scaledToFit().padding(60)
                }
                .frame(width: 420, height: 420).clipShape(RoundedRectangle(cornerRadius: 28))
                .background(RoundedRectangle(cornerRadius: 28).fill(JT.raise))
                Text(s.name).font(JT.marker(52)).foregroundColor(JT.mist).lineLimit(2)
                Text(Engine.eraName(s)).font(JT.body(28)).foregroundColor(JT.muted)
                ProgressView(value: min(player.time, max(player.length, 1)), total: max(player.length, 1)).tint(JT.lavender)
                HStack(spacing: 26) {
                    Button { player.previous() } label: { Image(systemName: "backward.fill") }
                    Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill") }
                    Button { player.next() } label: { Image(systemName: "forward.fill") }
                }
                lyrics
            }
        } else {
            VStack(alignment: .leading, spacing: 20) {
                Image("jt-era-halo").resizable().scaledToFit().frame(width: 260)
                Text("Nothing playing. Pick a song, or shuffle everything you have.").font(JT.body(30)).foregroundColor(JT.muted)
            }
        }
    }

    /// The line being sung, lit word by word, with the next line under it.
    @ViewBuilder private var lyrics: some View {
        if let lines = details?.lyrics, !lines.isEmpty, let n = lines.lastIndex(where: { $0.at <= player.time + 0.1 }) {
            let lit = Engine.litWords(lines, n, at: player.time).words
            let words = lines[n].line.split(separator: " ")
            VStack(alignment: .leading, spacing: 10) {
                (Text(words.prefix(lit).joined(separator: " ") + " ").foregroundColor(JT.lavender) + Text(words.dropFirst(lit).joined(separator: " ")).foregroundColor(JT.mist))
                    .font(JT.body(34, .bold)).lineLimit(2)
                if n + 1 < lines.count { Text(lines[n + 1].line).font(JT.body(26)).foregroundColor(JT.muted).lineLimit(1) }
            }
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
                Text("No playlists with Juice WRLD songs on your Plex server yet. Make one in Plex and it shows up here.").font(JT.body(28)).foregroundColor(JT.muted)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 50), count: 4), spacing: 50) {
                        ForEach(store.playlists.indices, id: \.self) { p in
                            Button { open = p } label: {
                                VStack(spacing: 14) {
                                    Image(eraSticker(store.playlists[p].title, fallback: p)).resizable().scaledToFit().frame(height: 150)
                                    Text(store.playlists[p].title).font(JT.body(28, .semibold)).lineLimit(1)
                                    Text("\(store.playlists[p].songs.count) songs").font(JT.body(22)).foregroundColor(.secondary)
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
