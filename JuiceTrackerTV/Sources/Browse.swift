import SwiftUI

// MARK: - Stats

struct StatsScreen: View {
    @EnvironmentObject private var store: TVStore
    @State private var wrapped = false

    var body: some View {
        let owned = store.owned
        let eras = Engine.eraStats(store.catalog, owned: owned, eras: store.eras).filter { $0.name != Engine.noEra && $0.total > 0 }
        let top = Array(owned.filter { store.plays($0) > 0 }.sorted { store.plays($0) > store.plays($1) }.prefix(10))
        let plays = owned.reduce(0) { $0 + store.plays($1) }
        let hours = owned.reduce(0.0) { $0 + Double(store.plays($1)) * (store.trackFor[$1]?.seconds ?? 0) } / 3600
        Screen(title: "Stats") {
            if WrappedReview.showing {
                Button { wrapped = true } label: {
                    HStack(spacing: 30) {
                        Image("jt-planet").resizable().scaledToFit().frame(height: 90)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Your \(String(WrappedReview.year)) Wrapped").font(JT.marker(48)).foregroundColor(JT.mist)
                            Text("Your year with Juice WRLD, in a few slides.").font(JT.body(24)).foregroundColor(JT.muted)
                        }
                        Spacer()
                        Image(systemName: "play.fill").font(.system(size: 40)).foregroundColor(JT.mist)
                    }
                    .padding(.horizontal, 40).padding(.vertical, 20).frame(width: 1640)
                    .background(LinearGradient(colors: [JT.purple, JT.lavender.opacity(0.75)], startPoint: .leading, endPoint: .trailing))
                }
                .buttonStyle(.card)
                .fullScreenCover(isPresented: $wrapped) { WrappedStory().environmentObject(store) }
            }
            HStack(alignment: .top, spacing: 70) {
                VStack(alignment: .leading, spacing: 26) {
                    HStack(spacing: 50) {
                        stat(Double(owned.count), "of \(store.catalog.count) songs")
                        stat(Double(plays), "plays on Plex")
                        stat(hours, "hours listened")
                    }
                    .glassPanel(24)
                    Text("Most played").font(JT.marker(40)).foregroundColor(JT.mist)
                    if top.isEmpty { Text("Play some songs and your favorites show up here.").font(JT.body(26)).foregroundColor(JT.muted) }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(top, id: \.self) { i in SongRow(song: i) { TVPlayer.shared.play(top, at: top.firstIndex(of: i) ?? 0) } }
                        }
                        .padding(24)
                    }
                }
                .frame(width: 820)
                VStack(alignment: .leading, spacing: 16) {
                    Text("By era").font(JT.marker(40)).foregroundColor(JT.mist)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(eras, id: \.name) { e in EraBar(era: e) }
                        }
                        .padding(20)
                    }
                }
                .glassPanel()
            }
        }
    }

    private func stat(_ big: Double, _ small: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            CountUp(target: big).font(JT.marker(70)).foregroundColor(JT.lavender).shadow(color: JT.lavender.opacity(0.6), radius: 14)
            Text(small).font(JT.body(24)).foregroundColor(JT.muted)
        }
    }
}

/// A number that counts up from zero when it first shows.
struct CountUp: View {
    let target: Double
    @State private var shown = 0.0
    var body: some View {
        Counting(value: shown)
            .onAppear { withAnimation(.easeOut(duration: 1.4)) { shown = target } }
            .onChange(of: target) { _, t in withAnimation(.easeOut(duration: 0.6)) { shown = t } }
    }
    private struct Counting: View, Animatable {
        var value: Double
        var animatableData: Double { get { value } set { value = newValue } }
        var body: some View { Text("\(Int(value.rounded()))").monospacedDigit() }
    }
}

/// An era's share of songs you have, as a bar; focusable so the remote can scroll the list.
private struct EraBar: View {
    let era: Engine.EraStat
    @FocusState private var focused: Bool
    @State private var filled = false // the bar fills in when it first shows
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(era.name).font(JT.body(26, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                Spacer()
                Text("\(era.have) / \(era.total)").font(JT.body(24)).foregroundColor(JT.muted)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule().fill(era.have == era.total ? AnyShapeStyle(JT.have) : AnyShapeStyle(LinearGradient(colors: [JT.purple, JT.lavender], startPoint: .leading, endPoint: .trailing)))
                        .frame(width: filled ? g.size.width * CGFloat(era.have) / CGFloat(max(era.total, 1)) : 0)
                        .shadow(color: (era.have == era.total ? JT.have : JT.lavender).opacity(0.6), radius: 6)
                }
            }
            .frame(height: 12)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(focused ? JT.raise : Color.clear))
        .scaleEffect(focused ? 1.03 : 1).animation(.easeOut(duration: 0.15), value: focused)
        .focusable().focused($focused)
        .onAppear { withAnimation(.easeOut(duration: 1.1).delay(0.15)) { filled = true } }
    }
}

// MARK: - Badges

struct BadgesScreen: View {
    @EnvironmentObject private var store: TVStore

    private struct Badge { let id, image, title, detail: String; let have, need: Int; var earned: Bool { have >= need } }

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
        Screen(title: "Badges") {
            Text("\(list.filter(\.earned).count) of \(list.count) earned. Era badges come from having every song of the era.").font(JT.body(26)).foregroundColor(JT.muted)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 40), count: 5), spacing: 40) {
                    ForEach(list, id: \.id) { b in
                        Button {} label: {
                            VStack(spacing: 12) {
                                Image(b.image).resizable().scaledToFit().frame(height: 120)
                                    .saturation(b.earned ? 1 : 0).opacity(b.earned ? 1 : 0.4)
                                    .shadow(color: b.earned ? JT.have.opacity(0.45) : .clear, radius: 18)
                                    .overlay { if b.earned { Shine(image: b.image) } }
                                Text(b.title).font(JT.body(24, .bold)).lineLimit(1)
                                Text(b.detail).font(JT.body(18)).foregroundColor(.secondary).lineLimit(2).multilineTextAlignment(.center)
                                ProgressView(value: Double(min(b.have, b.need)), total: Double(b.need)).tint(b.earned ? JT.have : JT.lavender)
                                Text(b.earned ? "Earned" : "\(b.have) of \(b.need)").font(JT.body(18, .semibold)).foregroundColor(b.earned ? JT.have : .secondary)
                            }
                            .padding(24).frame(maxWidth: .infinity, minHeight: 330)
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(40)
            }
        }
    }
}

/// A band of light sweeping across an earned badge every few seconds.
private struct Shine: View {
    let image: String
    @State private var sweep = false
    var body: some View {
        GeometryReader { g in
            LinearGradient(colors: [.clear, .white.opacity(0.75), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: g.size.width * 0.4).rotationEffect(.degrees(20))
                .offset(x: sweep ? g.size.width * 1.3 : -g.size.width * 0.7)
        }
        .mask(Image(image).resizable().scaledToFit())
        .allowsHitTesting(false)
        .onAppear { withAnimation(.easeInOut(duration: 1.3).delay(Double.random(in: 0...2)).repeatForever(autoreverses: false).delay(2.5)) { sweep = true } }
    }
}

// MARK: - Timeline

/// Songs by the month they were recorded, a column a month; press one to play the songs you have from it.
struct TimelineScreen: View {
    @EnvironmentObject private var store: TVStore
    @AppStorage("timelineMine") private var mineOnly = false

    var body: some View {
        let owned = store.owned
        let months = Dictionary(grouping: store.catalog.indices.filter { !mineOnly || owned.contains($0) }) { Engine.recordMonth(store.catalog[$0].recordDates) }
            .compactMap { k, v in k.map { ($0, v) } }.sorted { $0.0 < $1.0 }
        Screen(title: "Timeline") {
            HStack(spacing: 30) {
                Button(mineOnly ? "Showing: your songs" : "Showing: every song") { mineOnly.toggle() }
                Text("\(months.count) months, from the earliest recording to the last.").font(JT.body(24)).foregroundColor(JT.muted)
            }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 36) {
                    ForEach(months, id: \.0) { m, songs in
                        let mine = songs.filter(owned.contains)
                        Button { TVPlayer.shared.play(mine) } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                Artwork(song: mine.first ?? songs[0], side: 288, radius: 18)
                                Text(monthLabel(m)).font(JT.marker(36)).foregroundColor(JT.mist)
                                Text("\(mine.count) of \(songs.count) songs").font(JT.body(20)).foregroundColor(JT.muted)
                                ForEach(songs.prefix(5), id: \.self) { i in
                                    Text(store.catalog[i].name).font(JT.body(22, owned.contains(i) ? .semibold : .regular))
                                        .foregroundColor(owned.contains(i) ? JT.have : JT.muted.opacity(0.7)).lineLimit(1)
                                }
                                if songs.count > 5 { Text("and \(songs.count - 5) more").font(JT.body(20)).foregroundColor(.secondary) }
                                Spacer(minLength: 0)
                            }
                            .padding(26).frame(width: 340, height: 640, alignment: .topLeading)
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(40)
            }
        }
    }
}
