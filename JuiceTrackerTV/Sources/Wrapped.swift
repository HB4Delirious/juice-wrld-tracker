import SwiftUI

/// Your year of Juice WRLD from Plex's play history: the same numbers as the Mac app's Wrapped.
struct WrappedReview {
    var plays = 0, minutes = 0
    var top: [(song: Int, plays: Int)] = [], eras: [(name: String, plays: Int)] = []
    var month = "", months = [Int](repeating: 0, count: 12)
    /// Twelve months whatever calendar the device uses (some have thirteen).
    static let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.locale = .current; c.timeZone = .current; return c }()

    /// The year Wrapped covers: this one, or last year's in January.
    static var year: Int {
        let now = WrappedReview.cal.dateComponents([.year, .month], from: Date())
        return now.month == 1 ? now.year! - 1 : now.year!
    }
    /// Wrapped shows in December and January.
    static var showing: Bool { [12, 1].contains(WrappedReview.cal.component(.month, from: Date())) }

    @MainActor static func load() async throws -> WrappedReview {
        let store = TVStore.shared, cal = WrappedReview.cal
        let start = cal.date(from: DateComponents(year: year, month: 1, day: 1))!, end = cal.date(byAdding: .year, value: 1, to: start)!
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") { // the demo library's play counts, spread over the year
            return make(store.playCount.flatMap { i, n in (0..<n).map { k in (Optional(i), cal.date(byAdding: .day, value: (i * 7 + k * 41) % 365, to: start)!) } }, store: store)
        }
        #endif
        return make(try await Plex.history(since: start).filter { $0.at < end }.map { (store.songOf[$0.key], $0.at) }, store: store)
    }

    @MainActor static func make(_ log: [(song: Int?, at: Date)], store: TVStore) -> WrappedReview {
        let cal = WrappedReview.cal, catalog = store.catalog
        // only your Juice WRLD songs: the server's history also has other artists and other accounts
        let log = log.filter { $0.song.map(catalog.indices.contains) ?? false }
        var out = WrappedReview(plays: log.count) // plays > 0 means at least one top song
        var bySong: [Int: Int] = [:], byEra: [String: Int] = [:], seconds = 0.0
        for e in log {
            out.months[cal.component(.month, from: e.at) - 1] += 1
            guard let i = e.song, catalog.indices.contains(i) else { seconds += 180; continue } // not a catalog song: a typical length
            bySong[i, default: 0] += 1
            byEra[Engine.eraName(catalog[i]), default: 0] += 1
            seconds += store.trackFor[i]?.seconds ?? 180
        }
        out.minutes = Int(seconds / 60)
        out.top = bySong.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(5).map { ($0.key, $0.value) }
        out.eras = byEra.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(3).map { ($0.key, $0.value) }
        if out.months.filter({ $0 > 0 }).count > 1, let m = out.months.indices.max(by: { out.months[$0] < out.months[$1] }) { out.month = cal.monthSymbols[m] }
        return out
    }
}

/// Wrapped as a full-screen story: slides that move on by themselves, left and right on the remote to skip, Menu to leave.
struct WrappedStory: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: TVStore
    @State private var review: WrappedReview?
    @State private var problem = ""
    @State private var slide = 0
    @State private var spin = false
    @FocusState private var focused: Bool

    private let slides = 6
    private let perSong = 2.6 // each top song gets this long, with its clip
    private func seconds(_ s: Int) -> Double { s == 2 ? perSong * Double(max(review?.top.count ?? 1, 1)) + 1 : 6 }
    private var year: String { String(WrappedReview.year) }

    var body: some View {
        ZStack {
            SkyBackground()
            Stars(count: 300).scaleEffect(1.8).rotationEffect(.degrees(spin ? 360 : 0)).opacity(0.7)
                .onAppear { withAnimation(.linear(duration: 240).repeatForever(autoreverses: false)) { spin = true } }
            if let review, review.plays > 0 {
                page(review)
                    .id(slide)
                    .transition(.asymmetric(insertion: .scale(scale: 0.8).combined(with: .opacity), removal: .scale(scale: 1.2).combined(with: .opacity)))
                Segments(count: slides, at: slide, seconds: seconds(slide)).id(slide)
                    .frame(maxHeight: .infinity, alignment: .top).padding(.horizontal, 90).padding(.top, 50)
            } else {
                Text(!problem.isEmpty ? problem : review == nil ? "Counting your plays…" : "Nothing played on Plex in \(year) yet.")
                    .font(JT.body(34, .medium)).foregroundColor(JT.muted)
            }
        }
        .ignoresSafeArea()
        .focusable().focused($focused).focusEffectDisabled()
        .onAppear { focused = true }
        .onMoveCommand { d in if d == .left { go(slide - 1) } else if d == .right { go(slide + 1) } }
        .onExitCommand { dismiss() }
        .task { do { review = try await WrappedReview.load() } catch { problem = error.localizedDescription } }
        .task(id: review == nil ? -1 : slide) { // the timer for this slide
            guard review != nil else { return }
            try? await Task.sleep(for: .seconds(seconds(slide)))
            if !Task.isCancelled, slide + 1 < slides { go(slide + 1) }
        }
        .onDisappear { TVPlayer.shared.stopClip() }
    }

    private func go(_ n: Int) {
        guard (0..<slides).contains(n), review != nil else { return }
        TVPlayer.shared.stopClip()
        withAnimation(.spring(duration: 0.7, bounce: 0.25)) { slide = n }
    }

    @ViewBuilder private func page(_ r: WrappedReview) -> some View {
        switch slide {
        case 0: Intro(year: year)
        case 1: Numbers(review: r)
        case 2: TopSongs(review: r, perSong: perSong)
        case 3: TopEras(review: r)
        case 4: Months(review: r)
        default: Outro(year: year, review: r)
        }
    }
}

// MARK: - Slides

private struct Intro: View {
    let year: String
    @State private var turn = false
    var body: some View {
        VStack(spacing: 20) {
            Image("jt-planet").resizable().scaledToFit().frame(height: 260).shadow(color: JT.lavender.opacity(0.6), radius: 40)
                .rotationEffect(.degrees(turn ? 8 : -8)).scaleEffect(turn ? 1.06 : 0.96).rise()
            Text(year).font(JT.marker(220)).foregroundColor(JT.mist).shadow(color: JT.lavender.opacity(0.7), radius: 30).rise(0.2)
            Text("Wrapped").font(JT.marker(90)).foregroundColor(JT.lavender).rotationEffect(.degrees(-4)).rise(0.4)
            Text("Your year with Juice WRLD").font(JT.body(36, .medium)).foregroundColor(JT.muted).rise(0.7)
        }
        .onAppear { withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) { turn = true } }
    }
}

private struct Numbers: View {
    let review: WrappedReview
    var body: some View {
        VStack(spacing: 30) {
            Text("You pressed play").font(JT.marker(64)).foregroundColor(JT.mist).rise()
            CountUp(target: Double(review.plays)).font(JT.marker(200)).foregroundColor(JT.lavender).shadow(color: JT.lavender.opacity(0.7), radius: 30).rise(0.2)
            Text("times. That's").font(JT.body(40, .medium)).foregroundColor(JT.muted).rise(0.5)
            CountUp(target: Double(review.minutes)).font(JT.marker(130)).foregroundColor(JT.have).shadow(color: JT.have.opacity(0.5), radius: 24).rise(1.2)
            Text("minutes of Juice WRLD.").font(JT.body(40, .medium)).foregroundColor(JT.muted).rise(1.4)
        }
    }
}

private struct TopSongs: View {
    let review: WrappedReview
    let perSong: Double
    @EnvironmentObject private var store: TVStore
    @State private var at = 0
    var body: some View {
        let song = review.top[min(at, review.top.count - 1)].song
        HStack(spacing: 90) {
            Artwork(song: song, side: 560, radius: 40)
                .shadow(color: JT.lavender.opacity(0.5), radius: 40)
                .rotationEffect(.degrees(at % 2 == 0 ? -3 : 3))
                .id(song).transition(.asymmetric(insertion: .scale(scale: 0.6).combined(with: .opacity), removal: .scale(scale: 1.1).combined(with: .opacity)))
            VStack(alignment: .leading, spacing: 22) {
                Text("Your top songs").font(JT.marker(70)).foregroundColor(JT.mist).rise()
                ForEach(Array(review.top.enumerated()), id: \.offset) { n, t in
                    HStack(spacing: 24) {
                        Text("\(n + 1)").font(JT.marker(54)).foregroundColor(n == at ? JT.lavender : JT.muted).frame(width: 60)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.catalog[t.song].name).font(JT.body(38, .bold)).foregroundColor(JT.mist).lineLimit(1)
                            Text("\(t.plays) plays").font(JT.body(24)).foregroundColor(JT.muted)
                        }
                    }
                    .scaleEffect(n == at ? 1.1 : 1, anchor: .leading).opacity(n == at ? 1 : 0.55)
                    .rise(0.3 + Double(n) * 0.15)
                }
            }
            .frame(width: 760, alignment: .leading)
        }
        .task {
            for k in review.top.indices {
                withAnimation(.spring(duration: 0.6, bounce: 0.3)) { at = k }
                let s = review.top[k].song
                TVPlayer.shared.clip(s, from: min(45, (store.trackFor[s]?.seconds ?? 180) * 0.3), seconds: perSong)
                try? await Task.sleep(for: .seconds(perSong))
                if Task.isCancelled { return }
            }
        }
    }
}

private struct TopEras: View {
    let review: WrappedReview
    @State private var bob = false
    var body: some View {
        VStack(spacing: 60) {
            Text("Your top eras").font(JT.marker(80)).foregroundColor(JT.mist).rise()
            HStack(alignment: .bottom, spacing: 70) {
                ForEach(Array(review.eras.enumerated()), id: \.offset) { n, e in
                    VStack(spacing: 18) {
                        Image(eraSticker(e.name, fallback: n)).resizable().scaledToFit().frame(height: n == 0 ? 300 : 220)
                            .shadow(color: JT.lavender.opacity(0.5), radius: 30)
                            .offset(y: bob ? -16 : 10).rotationEffect(.degrees(bob ? 5 : -5))
                            .animation(.easeInOut(duration: 1.8 + Double(n) * 0.3).repeatForever(autoreverses: true), value: bob)
                        Text(e.name).font(JT.marker(n == 0 ? 54 : 42)).foregroundColor(n == 0 ? JT.lavender : JT.mist).lineLimit(1)
                        Text("\(e.plays) plays").font(JT.body(28)).foregroundColor(JT.muted)
                    }
                    .frame(width: 460)
                    .rise(0.4 + Double(n) * 0.25)
                }
            }
        }
        .onAppear { bob = true }
    }
}

private struct Months: View {
    let review: WrappedReview
    @State private var grown = false
    var body: some View {
        let most = max(review.months.max() ?? 1, 1), symbols = WrappedReview.cal.shortMonthSymbols
        VStack(spacing: 40) {
            Text(review.month.isEmpty ? "Your year, month by month" : "Your busiest month").font(JT.marker(64)).foregroundColor(JT.mist).rise()
            if !review.month.isEmpty {
                Text(review.month).font(JT.marker(150)).foregroundColor(JT.lavender).shadow(color: JT.lavender.opacity(0.6), radius: 30).rise(0.2)
            }
            HStack(alignment: .bottom, spacing: 26) {
                ForEach(0..<12, id: \.self) { m in
                    let busiest = WrappedReview.cal.monthSymbols[m] == review.month
                    VStack(spacing: 12) {
                        Capsule().fill(busiest ? AnyShapeStyle(LinearGradient(colors: [JT.lavender, JT.purple], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Color.white.opacity(0.25)))
                            .frame(width: 70, height: 20 + 320 * CGFloat(review.months[m]) / CGFloat(most))
                            .scaleEffect(y: grown ? 1 : 0.02, anchor: .bottom)
                            .animation(.spring(duration: 0.9, bounce: 0.35).delay(0.5 + Double(m) * 0.06), value: grown)
                        Text(symbols[m]).font(JT.body(24, busiest ? .bold : .regular)).foregroundColor(busiest ? JT.mist : JT.muted)
                    }
                }
            }
            .frame(height: 380, alignment: .bottom)
        }
        .onAppear { grown = true }
    }
}

private struct Outro: View {
    let year: String
    let review: WrappedReview
    @EnvironmentObject private var store: TVStore
    @State private var pulse = false
    var body: some View {
        VStack(spacing: 30) {
            Image("jt-era-999").resizable().scaledToFit().frame(height: 300)
                .shadow(color: JT.lavender.opacity(pulse ? 0.9 : 0.3), radius: 40).scaleEffect(pulse ? 1.08 : 0.96).rise()
            Text("That was your \(year).").font(JT.marker(96)).foregroundColor(JT.mist).rise(0.3)
            if let first = review.top.first {
                Text("\(store.catalog[first.song].name) was the one.").font(JT.body(40, .semibold)).foregroundColor(JT.lavender).rise(0.6)
            }
            Text("Long live Juice WRLD. 999").font(JT.body(34, .medium)).foregroundColor(JT.muted).rise(0.9)
            Text("Press Menu to go back").font(JT.body(24)).foregroundColor(JT.muted.opacity(0.6)).padding(.top, 30).rise(1.4)
        }
        .onAppear { withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { pulse = true } }
    }
}

// MARK: - Pieces

/// The bars along the top, one a slide; the current one fills while it shows.
private struct Segments: View {
    let count: Int, at: Int, seconds: Double
    @State private var fill = false
    var body: some View {
        HStack(spacing: 12) {
            ForEach(0..<count, id: \.self) { k in
                Capsule().fill(Color.white.opacity(0.2)).frame(height: 6)
                    .overlay(alignment: .leading) {
                        Capsule().fill(JT.mist).scaleEffect(x: k < at || (k == at && fill) ? 1 : 0.001, anchor: .leading)
                    }
            }
        }
        .onAppear { withAnimation(.linear(duration: seconds)) { fill = true } }
    }
}

private struct Rise: ViewModifier {
    let delay: Double
    @State private var shown = false
    func body(content: Content) -> some View {
        content.opacity(shown ? 1 : 0).offset(y: shown ? 0 : 80).scaleEffect(shown ? 1 : 0.85)
            .onAppear { withAnimation(.spring(duration: 0.8, bounce: 0.35).delay(delay)) { shown = true } }
    }
}
private extension View {
    /// Springs up into place after `delay` seconds.
    func rise(_ delay: Double = 0) -> some View { modifier(Rise(delay: delay)) }
}
