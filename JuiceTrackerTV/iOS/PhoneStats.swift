import SwiftUI

// Stats, badges and the timeline, from your Plex songs and plays (the TV's Browse.swift, sized for a phone).

struct PhoneStats: View {
    @EnvironmentObject private var store: TVStore
    var body: some View {
        let owned = store.owned
        let eras = Engine.eraStats(store.catalog, owned: owned, eras: store.eras).filter { $0.name != Engine.noEra && $0.total > 0 }
        let top = Array(owned.filter { store.plays($0) > 0 }.sorted { store.plays($0) > store.plays($1) }.prefix(10))
        let plays = owned.reduce(0) { $0 + store.plays($1) }
        let hours = owned.reduce(0.0) { $0 + Double(store.plays($1)) * (store.trackFor[$1]?.seconds ?? 0) } / 3600
        Page(title: "Stats") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                stat("\(owned.count)", "of \(store.catalog.count) songs", "music.note")
                stat("\(plays)", "plays on Plex", "play.fill")
                stat("\(Int(hours))", "hours listened", "clock.fill")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                link("Badges", "jt-heart", "What you've earned") { PhoneBadges() }
                link("Timeline", "jt-era-globe", "Songs by month") { PhoneTimeline() }
            }
            // side by side on a wide window, one after the other on a phone
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 24, alignment: .top)], alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Heading(text: "Most played")
                    if top.isEmpty { Text("Play some songs and your favorites show up here.").font(JT.body(15)).foregroundColor(JT.muted) }
                    ForEach(Array(top.enumerated()), id: \.offset) { n, i in PhoneSongRow(song: i) { TVPlayer.shared.play(top, at: n) } }
                }
                VStack(alignment: .leading, spacing: 12) {
                    Heading(text: "By era")
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(eras, id: \.name) { e in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack { Text(e.name).font(JT.body(15, .semibold)).foregroundColor(JT.mist); Spacer(); Text("\(e.have) / \(e.total)").font(JT.body(13).monospacedDigit()).foregroundColor(JT.muted) }
                                ProgressView(value: Double(e.have), total: Double(max(e.total, 1))).tint(e.have == e.total ? JT.have : JT.lavender)
                            }
                        }
                    }
                    .padding(16).card()
                }
            }
        }
    }

    private func link<D: View>(_ title: String, _ image: String, _ detail: String, @ViewBuilder _ dest: @escaping () -> D) -> some View {
        NavigationLink { dest() } label: {
            HStack(spacing: 12) {
                Image(image).resizable().scaledToFit().frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(JT.marker(19)).foregroundColor(JT.mist)
                    Text(detail).font(JT.body(12)).foregroundColor(JT.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(12).card()
        }
        .buttonStyle(.plain)
    }

    private func stat(_ big: String, _ small: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).foregroundColor(JT.lavender)
            Text(big).font(JT.marker(32)).foregroundColor(JT.mist).shadow(color: JT.lavender.opacity(0.6), radius: 8).lineLimit(1).minimumScaleFactor(0.6)
            Text(small).font(JT.body(12)).foregroundColor(JT.muted)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).card()
    }
}

struct PhoneBadges: View {
    @EnvironmentObject private var store: TVStore
    private struct Badge { let id, image, title, detail: String; let have, need: Int; var earned: Bool { have >= need } }

    // shortcut: the same badges as the TV's BadgesScreen, copied (Browse.swift is being changed on another branch); move both into one function when they merge.
    private var badges: [Badge] {
        let owned = store.owned, have = owned.count
        let released = store.catalog.indices.filter { Engine.isReleased(store.catalog[$0]) }
        let played = owned.filter { store.plays($0) > 0 }.count
        var out = [
            Badge(id: "first", image: "jt-heart", title: "First song", detail: "Your first song in the library.", have: have, need: 1),
            Badge(id: "100", image: "jt-sticker1", title: "Hundred club", detail: "100 songs in your library.", have: have, need: 100),
            Badge(id: "500", image: "jt-sticker3", title: "Five hundred deep", detail: "500 songs in your library.", have: have, need: 500),
            Badge(id: "999", image: "jt-era-999", title: "999 club", detail: "999 songs in your library.", have: have, need: 999),
            Badge(id: "1500", image: "jt-sticker5", title: "Vault keeper", detail: "1,500 songs in your library.", have: have, need: 1500),
            Badge(id: "all", image: "jt-planet", title: "The whole WRLD", detail: "Every song in the catalog.", have: have, need: max(store.catalog.count, 1)),
            Badge(id: "released", image: "jt-era-vinyl", title: "Every release", detail: "All officially released songs.",
                  have: released.filter(owned.contains).count, need: max(released.count, 1)),
            Badge(id: "plays", image: "jt-era-mic", title: "On repeat", detail: "100 different songs played.", have: played, need: 100),
        ]
        for (n, e) in Engine.eraStats(store.catalog, owned: owned, eras: store.eras).enumerated() where e.total >= 3 && e.name != Engine.noEra {
            out.append(Badge(id: "era-\(e.name)", image: eraSticker(e.name, fallback: n), title: e.name, detail: "Every song from this era.", have: e.have, need: e.total))
        }
        return out
    }

    var body: some View {
        let list = badges
        Page(title: "Badges") {
            Text("\(list.filter(\.earned).count) of \(list.count) earned.").font(JT.body(15)).foregroundColor(JT.muted)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                ForEach(list, id: \.id) { b in
                    VStack(spacing: 6) {
                        Image(b.image).resizable().scaledToFit().frame(height: 64)
                            .saturation(b.earned ? 1 : 0).opacity(b.earned ? 1 : 0.4)
                            .shadow(color: b.earned ? JT.have.opacity(0.45) : .clear, radius: 10)
                        Text(b.title).font(JT.body(15, .bold)).foregroundColor(JT.mist).lineLimit(1)
                        Text(b.detail).font(JT.body(12)).foregroundColor(JT.muted).lineLimit(2).multilineTextAlignment(.center)
                        ProgressView(value: Double(min(b.have, b.need)), total: Double(b.need)).tint(b.earned ? JT.have : JT.lavender)
                        Text(b.earned ? "Earned" : "\(b.have) of \(b.need)").font(JT.body(12, .semibold)).foregroundColor(b.earned ? JT.have : JT.muted)
                    }
                    .padding(12).frame(maxWidth: .infinity, minHeight: 190)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.07)))
                }
            }
        }
    }
}

/// Songs by the month they were recorded; tap a month to play the songs you have from it.
struct PhoneTimeline: View {
    @EnvironmentObject private var store: TVStore
    var body: some View {
        let owned = store.owned
        let months = Dictionary(grouping: store.catalog.indices) { Engine.recordMonth(store.catalog[$0].recordDates) }
            .compactMap { k, v in k.map { ($0, v) } }.sorted { $0.0 < $1.0 }
        Page(title: "Timeline") {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(months, id: \.0) { m, songs in
                    let mine = songs.filter(owned.contains)
                    Button { TVPlayer.shared.play(mine) } label: {
                        HStack(spacing: 12) {
                            Artwork(song: mine.first ?? songs[0], side: 56)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(monthLabel(m)).font(JT.marker(20)).foregroundColor(JT.mist)
                                Text("\(mine.count) of \(songs.count) songs").font(JT.body(13)).foregroundColor(JT.muted)
                            }
                            Spacer()
                            if !mine.isEmpty { Image(systemName: "play.fill").foregroundColor(JT.lavender) }
                        }
                    }
                    .buttonStyle(.plain).disabled(mine.isEmpty)
                }
            }
        }
    }
}
