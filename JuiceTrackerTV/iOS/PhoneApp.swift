import SwiftUI

// Juice Tracker for iPhone and iPad: the Apple TV app's library, player and games, sized for a hand. The store, player,
// Plex sign-in, artwork, meter, theme and sync are the TV's own files (project.yml); only the screens are here.

@main
struct JuiceTrackerPhoneApp: App {
    var body: some Scene {
        WindowGroup { PhoneRoot() }
    }
}

struct PhoneRoot: View {
    @StateObject private var store = TVStore.shared
    @ObservedObject private var player = TVPlayer.shared
    @State private var tab = "library"
    @State private var showPlayer = false

    var body: some View {
        TabView(selection: $tab) {
            Tab("Library", systemImage: "music.note", value: "library") { NavigationStack { LibraryScreen() } }
            Tab("Playlists", systemImage: "music.note.list", value: "playlists") { NavigationStack { PhonePlaylists() } }
            Tab("Games", systemImage: "gamecontroller", value: "games") { NavigationStack { GamesScreen() } }
            Tab("Stats", systemImage: "chart.bar", value: "stats") { NavigationStack { PhoneStats() } }
            Tab("Settings", systemImage: "gear", value: "settings") { NavigationStack { PhoneSettings() } }
        }
        .tint(JT.lavender)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                TVRemoteBar()
                if player.current != nil { MiniPlayer { showPlayer = true } }
            }
            .padding(.horizontal, 10).padding(.bottom, 54)
        }
        .sheet(isPresented: $showPlayer) { PhonePlayer() }
        .preferredColorScheme(.dark)
        .environmentObject(store)
        .task { TVSync.start(); PartyGuest.shared.start(); await store.load() }
        .onReceive(player.$picked.dropFirst()) { _ in showPlayer = true } // picking songs opens the player, as on the TV
    }
}

/// A phone screen's frame: the sky behind it, its title, and what's loading or missing.
struct Page<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @EnvironmentObject private var store: TVStore
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !store.status.isEmpty { Text(store.status).font(JT.body(15)).foregroundColor(JT.muted) }
                content
            }
            .padding(.horizontal).padding(.bottom, 90)
        }
        .background(SkyBackground())
        .navigationTitle(title)
    }
}

/// A song in a list: artwork, title and era, plays. Tapping it plays the list from here.
struct PhoneSongRow: View {
    let song: Int
    let action: () -> Void
    @EnvironmentObject private var store: TVStore
    var body: some View {
        let s = store.catalog[song]
        Button(action: action) {
            HStack(spacing: 12) {
                Artwork(song: song, side: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.name).font(JT.body(17, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                    Text(Engine.eraName(s)).font(JT.body(13)).foregroundColor(JT.muted).lineLimit(1)
                }
                Spacer()
                NowPlayingBars(song: song).scaleEffect(0.6)
                if store.plays(song) > 0 { Text("\(store.plays(song))").font(JT.body(13)).foregroundColor(JT.muted) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Library and search

struct LibraryScreen: View {
    @EnvironmentObject private var store: TVStore
    @State private var query = ""

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let songs = q.isEmpty ? store.ownedSorted
            : store.ownedSorted.filter { store.catalog[$0].name.localizedStandardContains(q) || Engine.eraName(store.catalog[$0]).localizedStandardContains(q) }
        Page(title: "Library") {
            if store.trackFor.isEmpty {
                EmptyState(image: "jt-sticker2", text: "Sign in to Plex in Settings and your songs show up here.").scaleEffect(0.7)
            } else {
                HStack {
                    Text("\(songs.count) song\(songs.count == 1 ? "" : "s")").font(JT.body(15)).foregroundColor(JT.muted)
                    Spacer()
                    Button { TVPlayer.shared.play(songs.shuffled()) } label: { Label("Shuffle", systemImage: "shuffle") }.buttonStyle(.borderedProminent)
                }
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(songs.enumerated()), id: \.element) { n, i in PhoneSongRow(song: i) { TVPlayer.shared.play(songs, at: n) } }
                }
            }
        }
        .searchable(text: $query, prompt: "Song or era")
    }
}

// MARK: - Playlists

struct PhonePlaylists: View {
    @EnvironmentObject private var store: TVStore
    var body: some View {
        Page(title: "Playlists") {
            if store.playlists.isEmpty {
                Text("No playlists with Juice WRLD songs on your Plex server yet. Make one in Plex and it shows up here.").font(JT.body(16)).foregroundColor(JT.muted)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 16) {
                ForEach(store.playlists.indices, id: \.self) { p in
                    NavigationLink { PlaylistPage(index: p) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Mosaic(songs: Array(store.playlists[p].songs.prefix(4)), side: 150)
                            Text(store.playlists[p].title).font(JT.body(16, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                            Text("\(store.playlists[p].songs.count) songs").font(JT.body(13)).foregroundColor(JT.muted)
                        }
                    }
                }
            }
        }
    }
}

struct PlaylistPage: View {
    let index: Int
    @EnvironmentObject private var store: TVStore
    var body: some View {
        let p = store.playlists.indices.contains(index) ? store.playlists[index] : (title: "Playlist", songs: [])
        Page(title: p.title) {
            HStack {
                Button { TVPlayer.shared.play(p.songs) } label: { Label("Play", systemImage: "play.fill") }.buttonStyle(.borderedProminent)
                Button { TVPlayer.shared.play(p.songs.shuffled()) } label: { Label("Shuffle", systemImage: "shuffle") }.buttonStyle(.bordered)
            }
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(Array(p.songs.enumerated()), id: \.offset) { n, i in PhoneSongRow(song: i) { TVPlayer.shared.play(p.songs, at: n) } }
            }
        }
    }
}

// MARK: - Settings: Plex sign-in and your other devices

struct PhoneSettings: View {
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var link = DeviceLink.shared
    @ObservedObject private var sync = SyncStore.shared
    @State private var code = ""
    @State private var error = ""
    @State private var signedIn = Plex.signedIn
    @State private var linking: Task<Void, Never>?

    var body: some View {
        Form {
            Section("Plex") {
                if signedIn {
                    Label("Playing from \(Plex.serverName)", systemImage: "checkmark.circle.fill").foregroundColor(JT.have)
                    Text("\(store.trackFor.count) of \(store.catalog.count) catalog songs found in your library.").foregroundColor(JT.muted)
                    Button("Read the library again") { Task { await store.loadLibrary() } }
                    Button("Sign out of Plex", role: .destructive) {
                        Plex.signOut(); signedIn = false; store.trackFor = [:]; store.songOf = [:]; store.playCount = [:]; store.playlists = []
                    }
                } else if !code.isEmpty {
                    Text("Go to plex.tv/link and enter this code:")
                    Text(code).font(.system(size: 44, weight: .heavy, design: .monospaced)).kerning(8).foregroundColor(JT.mist)
                    Link("Open plex.tv/link", destination: URL(string: "https://plex.tv/link")!)
                    Button("Cancel") { linking?.cancel(); code = "" }
                } else {
                    Text("Juice Tracker plays your songs from your Plex server. Sign in once and your library, playlists and play counts show up.")
                    Button("Sign in to Plex") { signIn() }
                }
                if !error.isEmpty { Text(error).foregroundColor(JT.missing) }
            }
            Section("Your other devices") {
                Toggle("Sync with my Mac, PC and Apple TV", isOn: $sync.on)
                if link.peers.isEmpty { Text("None found on this network yet.").foregroundColor(JT.muted) }
                ForEach(link.peers, id: \.id) { p in Label(p.name, systemImage: p.kind == "tv" ? "appletv" : p.kind == "phone" ? "iphone" : "desktopcomputer") }
                if let at = sync.lastSync { Text("Last synced \(at.formatted(.relative(presentation: .named)))").foregroundColor(JT.muted) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(SkyBackground())
        .navigationTitle("Settings")
    }

    private func signIn() {
        error = ""
        linking = Task {
            do {
                let pin = try await Plex.startLink()
                code = pin.code
                for _ in 0..<450 { // the code lasts 15 minutes; check every 2 seconds
                    try await Task.sleep(nanoseconds: 2_000_000_000)
                    if let token = try await Plex.linked(pin: pin.id) {
                        try await Plex.connect(userToken: token)
                        code = ""; signedIn = true
                        await store.loadLibrary()
                        return
                    }
                }
                code = ""; error = "The code ran out. Try again."
            } catch is CancellationError {
            } catch {
                code = ""; self.error = error.localizedDescription
            }
        }
    }
}
