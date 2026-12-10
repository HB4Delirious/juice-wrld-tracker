import Combine
import SwiftUI

// Juice Tracker for iPhone and iPad: the Apple TV app's library, player and games, sized for a hand. The store, player,
// Plex sign-in, artwork, meter, theme and sync are the TV's own files (project.yml); only the screens are here.

@main
struct JuiceTrackerPhoneApp: App {
    init() {
        // big titles in the app's marker lettering, as on the Mac and TV
        if let marker = UIFont(name: "PermanentMarker-Regular", size: 34) {
            UINavigationBar.appearance().largeTitleTextAttributes = [.font: marker, .foregroundColor: UIColor(JT.mist)]
        }
    }
    var body: some Scene {
        WindowGroup { PhoneRoot() }
    }
}

/// Tabs on a narrow window, a sidebar on a wide one (iPad, an opened iPhone Duo); every layout below follows the
/// window's own size, so folding, unfolding and turning the phone just re-lays it out.
struct PhoneRoot: View {
    @StateObject private var store = TVStore.shared
    @ObservedObject private var player = TVPlayer.shared
    @ObservedObject private var nav = PhoneNav.shared
    @ObservedObject private var party = PartyGuest.shared
    @State private var showPlayer = false
    @State private var showSettings = false

    var body: some View {
        TabView(selection: $nav.tab) {
            Tab("Home", systemImage: "house.fill", value: "home") { stack { PhoneHome(showSettings: $showSettings) } }
            Tab("Library", systemImage: "music.note", value: "library") { stack { LibraryScreen() } }
            Tab("Playlists", systemImage: "music.note.list", value: "playlists") { stack { PhonePlaylists() } }
            Tab("Games", systemImage: "gamecontroller.fill", value: "games") { stack { GamesScreen() } }
            Tab("Stats", systemImage: "chart.bar.fill", value: "stats") { stack { PhoneStats() } }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(JT.lavender)
        .fullScreenCover(isPresented: $showPlayer) { PhonePlayer().environmentObject(store) }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                PhoneSettings().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showSettings = false } } }
            }
            .environmentObject(store)
        }
        .preferredColorScheme(.dark)
        .environmentObject(store)
        .task { TVSync.start(); PartyGuest.shared.start(); await store.load() }
        .onReceive(player.$picked.dropFirst()) { _ in showPlayer = true } // picking songs opens the player, as on the TV
        .onOpenURL { url in
            PhoneNav.shared.handle(url)
            if url.host() == "player", player.current != nil { showPlayer = true }
        }
        .onReceive(nav.$game.compactMap { $0 }) { _ in showPlayer = false } // a game opened by Siri or a widget shows over the player
        // the widgets and the Watch follow the music, the library and today's games (at most once a second; settings
        // change often while playing, so waiting for a quiet second could wait forever)
        .onReceive(player.objectWillChange.merge(with: store.objectWillChange)
            .merge(with: NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification).map { _ in })
            .throttle(for: .seconds(1), scheduler: RunLoop.main, latest: true)) { _ in PhoneGlance.update(); PhoneWatch.shared.update() }
        .onReceive(party.objectWillChange.debounce(for: .milliseconds(300), scheduler: RunLoop.main)) { _ in PartyLive.sync(party) }
    }

    /// A tab's navigation, with what's playing (here or on the TV) pinned above the tab bar, on pushed pages too.
    private func stack<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        NavigationStack { content() }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 8) {
                    TVRemoteBar()
                    MiniPlayer { showPlayer = true }
                }
                .padding(.horizontal, 12).padding(.bottom, 6)
                .frame(maxWidth: 640)
            }
    }
}

/// A phone screen's frame: the sky behind it, its title, and what's loading or missing. On a wide window the content
/// stays a readable width in the middle.
struct Page<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @EnvironmentObject private var store: TVStore
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !store.status.isEmpty { Text(store.status).font(JT.body(15)).foregroundColor(JT.muted) }
                content
            }
            .padding(.horizontal, 18).padding(.bottom, 24)
            .frame(maxWidth: 1000).frame(maxWidth: .infinity)
        }
        .background(SkyBackground())
        .navigationTitle(title)
    }
}

/// A section heading in marker lettering.
struct Heading: View {
    let text: String
    var body: some View { Text(text).font(JT.marker(24)).foregroundColor(JT.mist).padding(.top, 6) }
}

extension View {
    /// The app's glass card: frosted, a faint lavender edge.
    func card(_ radius: CGFloat = 20) -> some View {
        background(RoundedRectangle(cornerRadius: radius).fill(.ultraThinMaterial.opacity(0.6)))
            .background(RoundedRectangle(cornerRadius: radius).fill(Color.white.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(JT.lavender.opacity(0.18)))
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
                Artwork(song: song, side: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(s.name).font(JT.body(16, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                    Text(Engine.eraName(s)).font(JT.body(13)).foregroundColor(JT.muted).lineLimit(1)
                }
                Spacer(minLength: 4)
                NowPlayingBars(song: song).scaleEffect(0.6)
                if store.plays(song) > 0 {
                    Label("\(store.plays(song))", systemImage: "play.fill").labelStyle(.titleAndIcon).font(JT.body(12)).foregroundColor(JT.muted)
                }
            }
            .padding(8).padding(.trailing, 6)
            .contentShape(Rectangle())
            .card(16)
        }
        .buttonStyle(.plain)
    }
}

/// Song rows in one column on a phone, more side by side as the window widens.
struct SongGrid: View {
    let songs: [Int]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 10)], spacing: 10) {
            ForEach(Array(songs.enumerated()), id: \.offset) { n, i in PhoneSongRow(song: i) { TVPlayer.shared.play(songs, at: n) } }
        }
    }
}

// MARK: - Home

struct PhoneHome: View {
    @Binding var showSettings: Bool
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var party = PartyGuest.shared

    var body: some View {
        let mine = store.trackFor.filter { $0.key < store.catalog.count }
        let recent = mine.filter { $0.value.lastPlayed > 0 }.sorted { $0.value.lastPlayed > $1.value.lastPlayed }.prefix(20).map(\.key)
        let most = Array(mine.keys.filter { store.plays($0) > 0 }.sorted { store.plays($0) > store.plays($1) }.prefix(20))
        let eras = Engine.eraStats(store.catalog, owned: store.owned, eras: store.eras).filter { $0.name != Engine.noEra && $0.have > 0 }
        Page(title: "Juice Tracker") {
            if store.trackFor.isEmpty {
                hero(sticker: "jt-sticker2", title: "Bring your music", detail: "Sign in to Plex and your Juice WRLD songs show up here.", button: "Sign in") { showSettings = true }
            } else {
                hero(sticker: "jt-planet", title: "Shuffle everything", detail: "\(store.trackFor.count) songs" + (Plex.serverName.isEmpty ? "" : " from \(Plex.serverName)"), button: "Play") {
                    TVPlayer.shared.play(store.ownedSorted.shuffled())
                }
            }
            if let tv = party.tv {
                NavigationLink { PhonePartyScreen() } label: {
                    HStack(spacing: 14) {
                        Image("jt-sticker6").resizable().scaledToFit().frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Party on \(tv.name)").font(JT.marker(20)).foregroundColor(JT.mist)
                            Text(party.joined ? "You're in. Tap to answer." : "A game is starting. Tap to join.").font(JT.body(14)).foregroundColor(JT.muted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundColor(JT.lavender)
                    }
                    .padding(14).card()
                }
                .buttonStyle(.plain)
            }
            if !recent.isEmpty { shelf("Jump back in", recent) }
            if !eras.isEmpty {
                Heading(text: "Your eras")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(eras.enumerated()), id: \.element.name) { n, e in
                            Button {
                                TVPlayer.shared.play(store.ownedSorted.filter { Engine.eraName(store.catalog[$0]) == e.name }.shuffled())
                            } label: {
                                VStack(spacing: 6) {
                                    Image(eraSticker(e.name, fallback: n)).resizable().scaledToFit().frame(height: 64)
                                    Text(e.name).font(JT.body(14, .bold)).foregroundColor(JT.mist).lineLimit(1)
                                    Text("\(e.have) song\(e.have == 1 ? "" : "s")").font(JT.body(12)).foregroundColor(JT.muted)
                                }
                                .frame(width: 116).padding(.vertical, 12).card(18)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .scrollClipDisabled()
            }
            if !most.isEmpty { shelf("On repeat", most) }
            if !store.playlists.isEmpty {
                Heading(text: "Your playlists")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(store.playlists.indices, id: \.self) { p in
                            NavigationLink { PlaylistPage(index: p) } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Mosaic(songs: Array(store.playlists[p].songs.prefix(4)), side: 140)
                                    Text(store.playlists[p].title).font(JT.body(14, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                                }
                                .frame(width: 140)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .scrollClipDisabled()
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showSettings = true } label: { Image(systemName: "gearshape.fill") }.accessibilityLabel("Settings")
            }
        }
    }

    private func hero(sticker: String, title: String, detail: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(JT.marker(28)).foregroundColor(.white).lineLimit(2).minimumScaleFactor(0.7)
                Text(detail).font(JT.body(15)).foregroundColor(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                Button(action: action) {
                    Label(button, systemImage: button == "Play" ? "shuffle" : "arrow.right.circle.fill")
                        .font(JT.body(16, .bold)).padding(.horizontal, 18).padding(.vertical, 10)
                        .background(Capsule().fill(.white)).foregroundColor(JT.purple)
                }
                .buttonStyle(.plain).padding(.top, 4)
            }
            Spacer(minLength: 0)
            Image(sticker).resizable().scaledToFit().frame(width: 110, height: 110)
                .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 26).fill(LinearGradient(colors: [JT.purple, JT.lavender.opacity(0.9), JT.blue.opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(Color.white.opacity(0.25)))
        .shadow(color: JT.lavender.opacity(0.35), radius: 20, y: 8)
    }

    /// A row of covers you scroll sideways; tapping one plays the row from it.
    private func shelf(_ title: String, _ songs: [Int]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Heading(text: title)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(Array(songs.enumerated()), id: \.offset) { n, i in
                        Button { TVPlayer.shared.play(songs, at: n) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Artwork(song: i, side: 140, radius: 18).shadow(color: .black.opacity(0.35), radius: 8, y: 4)
                                Text(store.catalog[i].name).font(JT.body(14, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                                Text(Engine.eraName(store.catalog[i])).font(JT.body(12)).foregroundColor(JT.muted).lineLimit(1)
                            }
                            .frame(width: 140)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }
}

// MARK: - Library and search

struct LibraryScreen: View {
    @EnvironmentObject private var store: TVStore
    @State private var query = ""
    @StateObject private var lyrics = LyricSearch()

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let songs = q.isEmpty ? store.ownedSorted
            : store.ownedSorted.filter { store.catalog[$0].name.localizedStandardContains(q) || Engine.eraName(store.catalog[$0]).localizedStandardContains(q) }
        Page(title: "Library") {
            if store.trackFor.isEmpty {
                EmptyState(image: "jt-sticker2", text: "Sign in to Plex from Home and your songs show up here.").scaleEffect(0.7)
            } else {
                HStack {
                    Text("\(songs.count) song\(songs.count == 1 ? "" : "s")").font(JT.body(15)).foregroundColor(JT.muted)
                    Spacer()
                    Button { TVPlayer.shared.play(songs.shuffled()) } label: { Label("Shuffle", systemImage: "shuffle").font(JT.body(15, .bold)) }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                }
                SongGrid(songs: songs)
                LyricResults(hits: q.isEmpty ? [] : lyrics.hits)
            }
        }
        .searchable(text: $query, prompt: "Song, era or a line from it")
        .task(id: query) { await lyrics.run(query, store: store) }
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
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 18) {
                ForEach(store.playlists.indices, id: \.self) { p in
                    NavigationLink { PlaylistPage(index: p) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            // the cover fills its column, whatever width the window gives it
                            Color.clear.aspectRatio(1, contentMode: .fit)
                                .overlay { GeometryReader { g in Mosaic(songs: Array(store.playlists[p].songs.prefix(4)), side: g.size.width) } }
                                .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
                            Text(store.playlists[p].title).font(JT.body(16, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                            Text("\(store.playlists[p].songs.count) songs").font(JT.body(13)).foregroundColor(JT.muted)
                        }
                    }
                    .buttonStyle(.plain)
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
                Button { TVPlayer.shared.play(p.songs) } label: { Label("Play", systemImage: "play.fill").font(JT.body(15, .bold)) }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                Button { TVPlayer.shared.play(p.songs.shuffled()) } label: { Label("Shuffle", systemImage: "shuffle").font(JT.body(15, .bold)) }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule)
            }
            SongGrid(songs: p.songs)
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
