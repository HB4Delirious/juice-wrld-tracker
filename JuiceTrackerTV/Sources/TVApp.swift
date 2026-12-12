import SwiftUI

@main
struct JuiceTrackerTVApp: App {
    var body: some Scene {
        WindowGroup { RootView() }
    }
}

/// The sidebar the user picked: Listen (Player, Playlists, Stats, Badges), Browse (Timeline), Games, and Settings.
struct RootView: View {
    @StateObject private var store = TVStore.shared
    @AppStorage("tab") private var tab = "player"

    var body: some View {
        TabView(selection: $tab) {
            TabSection("Listen") {
                Tab("Player", systemImage: "play.circle", value: "player") { PlayerScreen() }
                Tab("Playlists", systemImage: "music.note.list", value: "playlists") { PlaylistsScreen() }
                Tab("Stats", systemImage: "chart.bar", value: "stats") { StatsScreen() }
                Tab("Badges", systemImage: "rosette", value: "badges") { BadgesScreen() }
            }
            TabSection("Browse") {
                Tab("Timeline", systemImage: "calendar", value: "timeline") { TimelineScreen() }
            }
            TabSection("Games") {
                Tab("Trivia", systemImage: "questionmark.bubble", value: "trivia") { TriviaScreen() }
                Tab("Heardle", systemImage: "ear", value: "heardle") { HeardleScreen() }
                Tab("Wordle", systemImage: "character.textbox", value: "wordle") { WordleScreen() }
                Tab("Tier list", systemImage: "list.number", value: "tiers") { TierListScreen() }
                Tab("Party", systemImage: "person.3", value: "party") { PartyScreen() }
            }
            Tab("Settings", systemImage: "gear", value: "settings") { SettingsScreen() }
            Tab("Search", systemImage: "magnifyingglass", value: "search") { SearchScreen() }
        }
        .tabViewStyle(.sidebarAdaptable)
        .background(SkyBackground())
        .preferredColorScheme(.dark)
        .environmentObject(store)
        .task {
            TVSync.start(); await store.load(); TopShelf.write(store)
            #if DEBUG
            // simulator checks: -partygame trivia (or heardle) opens a party game at launch
            let args = ProcessInfo.processInfo.arguments
            if let k = args.firstIndex(of: "-partygame"), k + 1 < args.count {
                try? await Task.sleep(nanoseconds: 1_000_000_000) // after the demo's jump to the Player
                tab = "party"; PartyHost.shared.open(args[k + 1])
            }
            #endif
        }
        .onOpenURL { url in Task { await TopShelf.open(url) } }
        .onReceive(TVPlayer.shared.$picked.dropFirst()) { _ in tab = "player" } // picking a song anywhere jumps to the Player
    }
}

/// A screen's frame: the sky, its title, and a line saying what's loading or missing.
struct Screen<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @EnvironmentObject private var store: TVStore
    var body: some View {
        ZStack(alignment: .topLeading) {
            SkyBackground()
            VStack(alignment: .leading, spacing: 30) {
                ScreenTitle(text: title)
                if !store.status.isEmpty { Text(store.status).font(JT.body(26)).foregroundColor(JT.muted) }
                content
            }
            .padding(.horizontal, 80).padding(.top, 50)
        }
    }
}

// MARK: - Settings: signing in to Plex

struct SettingsScreen: View {
    @EnvironmentObject private var store: TVStore
    @State private var code = ""
    @State private var error = ""
    @State private var signedIn = Plex.signedIn
    @State private var linking: Task<Void, Never>?

    var body: some View {
        Screen(title: "Settings") {
            VStack(alignment: .leading, spacing: 26) {
                if signedIn {
                    Label("Playing from Plex: \(Plex.serverName)", systemImage: "checkmark.circle.fill").font(JT.body(34, .bold)).foregroundColor(JT.have)
                    Text("\(store.trackFor.count) of \(store.catalog.count) catalog songs found in your library.").font(JT.body(26)).foregroundColor(JT.muted)
                    HStack(spacing: 30) {
                        Button("Read the library again") { Task { await store.loadLibrary() } }
                        Button("Sign out of Plex") { Plex.signOut(); signedIn = false; store.trackFor = [:]; store.songOf = [:]; store.playCount = [:]; store.playlists = []; TopShelf.write(store) }
                    }
                } else if !code.isEmpty {
                    Text("On your phone or computer, go to").font(JT.body(30)).foregroundColor(JT.muted)
                    Text("plex.tv/link").font(JT.marker(60)).foregroundColor(JT.lavender)
                    Text("and enter this code:").font(JT.body(30)).foregroundColor(JT.muted)
                    Text(code).font(.system(size: 90, weight: .heavy, design: .monospaced)).foregroundColor(JT.mist).kerning(14)
                    Button("Cancel") { linking?.cancel(); code = "" }
                } else {
                    HStack(spacing: 30) {
                        Image("jt-logo").resizable().scaledToFit().frame(height: 110)
                        Text("Juice Tracker plays your songs from your Plex server. Sign in once and your library, playlists and play counts show up.")
                            .font(JT.body(30)).foregroundColor(JT.mist)
                    }
                    Button { link() } label: { Label("Sign in to Plex", systemImage: "person.crop.circle.badge.checkmark").font(JT.body(30, .bold)) }
                        .buttonStyle(.borderedProminent).tint(JT.lavender)
                }
                if !error.isEmpty { Text(error).font(JT.body(26)).foregroundColor(JT.missing) }
            }
            .frame(maxWidth: 1200, alignment: .leading)
            .glassPanel()
            Text("Juice Tracker for Apple TV · songs from your Plex server, details from juicewrldapi.com").font(JT.body(20)).foregroundColor(JT.muted.opacity(0.7))
        }
    }

    private func link() {
        error = ""
        linking = Task {
            do {
                let pin = try await Plex.startLink()
                code = pin.code
                // The code lasts 15 minutes; check every 2 seconds.
                for _ in 0..<450 {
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
