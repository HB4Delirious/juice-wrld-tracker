import SwiftUI

// The Mac app's Player on the TV: deep space in the song's colors, the black hole with its spinning disc, the clock over
// it, the cover on a tilted glass card, the line being sung, the queue on a panel turned toward the middle, and the
// control pill at the bottom. Your songs slide in from the right.

struct PlayerScreen: View {
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    @State private var browsing = false
    @State private var wave: (scale: CGFloat, alpha: Double) = (1, 0) // the ring that rolls out when a new song starts

    var body: some View {
        let palette = player.palette
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let hole = min(w * 0.19, h * 0.33), cx = w / 2, cy = h * 0.44
            ZStack {
                Circle().stroke(AngularGradient(colors: [palette.a, palette.b, palette.c, palette.a], center: .center), lineWidth: 4)
                    .frame(width: hole, height: hole).blur(radius: 2).scaleEffect(wave.scale).opacity(wave.alpha)
                    .position(x: cx, y: cy)
                BlackHole(palette: palette, size: hole, playing: player.playing).position(x: cx, y: cy)
                PlayerClock(size: hole * 0.34, glow: palette.a).position(x: cx, y: cy - hole * 0.66)
                let words = min(w * 0.36, 720)
                KaraokeLine(glow: palette.a).frame(width: words).position(x: cx - hole * 0.04 + words / 2, y: cy + hole * 0.32)
                CoverCard().frame(width: hole * 0.62).position(x: cx - hole * 0.42, y: cy + hole * 0.46)
                QueuePanel().frame(width: 360).position(x: max(230, cx - hole * 1.75), y: cy)
                ControlBar(browsing: $browsing).frame(width: min(w - 120, 1180)).position(x: cx, y: h - 80)
                if store.trackFor.isEmpty {
                    Text(store.status.isEmpty ? "Sign in to Plex in Settings to play your music." : store.status)
                        .font(JT.body(28, .semibold)).foregroundColor(JT.mist).padding(.horizontal, 30).padding(.vertical, 16)
                        .background(Capsule().fill(Color.black.opacity(0.6))).position(x: cx, y: h * 0.08)
                }
                if browsing {
                    SongPicker { browsing = false }
                        .frame(width: 760, height: h - 60).position(x: w - 380 - 20, y: h / 2)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.25), value: browsing)
        }
        .background(SpaceField(palette: palette).ignoresSafeArea())
        .onChange(of: player.current) { _, _ in rollWave() }
    }

    /// A new song: a ring in its colors rolls out from the hole.
    private func rollWave() {
        var still = Transaction(); still.disablesAnimations = true
        withTransaction(still) { wave = (1, 0.9) }
        DispatchQueue.main.async { withAnimation(.easeOut(duration: 1.6)) { wave = (2.8, 0) } }
    }
}

/// Deep space: black, faint glows in the song's colors, and stars (the same ones every time).
private struct SpaceField: View {
    let palette: CoverPalette
    var body: some View {
        ZStack {
            Color.black
            RadialGradient(colors: [palette.b.opacity(0.18), .clear], center: UnitPoint(x: 0.82, y: 0.12), startRadius: 0, endRadius: 900)
            RadialGradient(colors: [palette.a.opacity(0.14), .clear], center: UnitPoint(x: 0.12, y: 0.88), startRadius: 0, endRadius: 900)
            Stars()
        }
    }
}

/// The hole: a black disc ringed in white, a glowing ring that breathes while music plays, and the tilted accretion disc
/// spinning around it (its far half behind the hole, its near half in front).
private struct BlackHole: View {
    let palette: CoverPalette
    let size: CGFloat
    let playing: Bool
    @State private var spin = false
    @State private var breathe = false

    var body: some View {
        ZStack {
            disc(near: false)
            Circle().stroke(AngularGradient(colors: [palette.a, palette.b, palette.c, palette.a], center: .center), lineWidth: size * 0.05)
                .frame(width: size * 1.1, height: size * 1.1).blur(radius: size * 0.03)
                .scaleEffect(playing && breathe ? 1.06 : 1).opacity(playing && breathe ? 1 : 0.6)
            Circle().fill(Color.black).frame(width: size, height: size).shadow(color: palette.b.opacity(0.6), radius: 30)
            Circle().stroke(Color.white.opacity(0.95), lineWidth: 3).frame(width: size, height: size).shadow(color: .white.opacity(0.7), radius: 8)
            disc(near: true)
        }
        .frame(width: size * 2.6, height: size * 2.6)
        .onAppear {
            withAnimation(.linear(duration: 90).repeatForever(autoreverses: false)) { spin = true }
            withAnimation(.easeInOut(duration: 1.1).repeatForever()) { breathe = true }
        }
        .allowsHitTesting(false)
    }

    private func disc(near: Bool) -> some View {
        let span = size * 2.5
        return ZStack {
            Circle().stroke(AngularGradient(colors: [palette.a, palette.b.opacity(0.35), palette.c, palette.a.opacity(0.3), palette.b, palette.a], center: .center), lineWidth: size * 0.2)
                .frame(width: size * 1.95, height: size * 1.95).blur(radius: size * 0.035).opacity(0.9)
            Circle().stroke(AngularGradient(colors: [.white.opacity(0.8), palette.a.opacity(0.2), .white.opacity(0.55), palette.b.opacity(0.2), .white.opacity(0.8)], center: .center),
                            lineWidth: size * 0.04)
                .frame(width: size * 1.55, height: size * 1.55).blur(radius: size * 0.01)
            Circle().stroke(palette.c.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [2, 16])).frame(width: size * 2.35, height: size * 2.35)
            Sparks(colors: [palette.a, palette.b, .white]).frame(width: span, height: span)
                .rotationEffect(.degrees(spin ? -360 * 90 / 41 : 0)) // the inner sparks orbit faster
        }
        .frame(width: span, height: span)
        .rotationEffect(.degrees(spin ? -360 : 0))
        .mask(LinearGradient(colors: [.black, .black.opacity(0.5)], startPoint: .leading, endPoint: .trailing)) // brighter on the side turning toward you
        .scaleEffect(x: 1, y: 0.24)
        .rotationEffect(.degrees(-8))
        .frame(width: size * 2.6, height: size * 2.6)
        .mask(VStack(spacing: 0) { Rectangle().opacity(near ? 0 : 1); Rectangle().opacity(near ? 1 : 0) })
    }
}

/// Specks of light through the disc (the same ones every time).
private struct Sparks: View {
    let colors: [Color]
    var body: some View {
        Canvas { ctx, size in
            var seed: UInt64 = 1998
            func next() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(Double(seed >> 11) / Double(UInt64(1) << 53)) }
            let c = size.width / 2
            for k in 0..<90 {
                let angle = next() * .pi * 2, r = c * 0.96 * (0.6 + next() * 0.36), d = 1.5 + next() * 3.5
                ctx.fill(Path(ellipseIn: CGRect(x: c + cos(angle) * r - d / 2, y: c + sin(angle) * r - d / 2, width: d, height: d)),
                         with: .color(colors[k % 3].opacity(0.5 + next() * 0.5)))
            }
        }
    }
}

/// The date, then the time big and condensed, fading toward the hole.
private struct PlayerClock: View {
    let size: CGFloat
    let glow: Color
    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("jmm")
        f.dateFormat = f.dateFormat.replacingOccurrences(of: "a", with: "").trimmingCharacters(in: .whitespaces)
        return f
    }()
    var body: some View {
        TimelineView(.everyMinute) { ctx in
            VStack(spacing: 0) {
                Text(ctx.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())).font(JT.body(26, .semibold)).foregroundColor(JT.mist.opacity(0.85))
                Text(Self.time.string(from: ctx.date))
                    .font(.custom("HelveticaNeue-CondensedBold", size: size))
                    .foregroundStyle(LinearGradient(colors: [.white.opacity(0.92), .white.opacity(0.12)], startPoint: .top, endPoint: .bottom))
                    .shadow(color: glow.opacity(0.45), radius: 24)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The line being sung, its words lighting up as the song gets to them; the word being sung takes the song's color.
private struct KaraokeLine: View {
    let glow: Color
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    @State private var lines: [Engine.LrcLine] = []

    var body: some View {
        Group {
            if !lines.isEmpty, let n = lines.lastIndex(where: { $0.at <= player.time + 0.1 }) {
                let words = lines[n].line.split(separator: " ").map(String.init)
                let (lit, singing) = Engine.litWords(lines, n, at: player.time)
                (words.isEmpty ? Text("♪") : words.enumerated().reduce(Text("")) { line, w in
                    line + Text((w.offset == 0 ? "" : " ") + w.element)
                        .foregroundColor(w.offset == lit - 1 && singing ? glow : w.offset < lit ? .white : .white.opacity(0.28))
                })
                .shadow(color: glow.opacity(0.55), radius: 14)
                .id(n).transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            } else if player.current == nil {
                Text("Press play").foregroundColor(.white.opacity(0.5))
            }
        }
        .font(JT.body(46, .heavy))
        .lineLimit(3)
        .shadow(color: .black.opacity(0.7), radius: 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeOut(duration: 0.3), value: lines.lastIndex(where: { $0.at <= player.time + 0.1 }))
        .task(id: player.current) { lines = []; if let i = player.current { lines = await store.details(i).lyrics } }
        .allowsHitTesting(false)
    }
}

/// The cover on a glassy card, tilted toward the hole.
private struct CoverCard: View {
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    var body: some View {
        let song = player.current.map { store.catalog[$0] }
        VStack(spacing: 8) {
            Color.clear.aspectRatio(1, contentMode: .fit)
                .overlay(Group {
                    if let img = player.cover { Image(uiImage: img).resizable().scaledToFill() } else { Image("jt-logo").resizable().scaledToFit().padding(36).opacity(0.85) }
                })
                .clipShape(RoundedRectangle(cornerRadius: 16))
            Text(song?.name ?? "Nothing playing").font(JT.body(24, .semibold)).foregroundColor(.white).lineLimit(1)
            Text(song.map(Engine.eraName) ?? "Juice WRLD").font(JT.body(19)).foregroundColor(JT.mist.opacity(0.7)).lineLimit(1)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22).fill(LinearGradient(colors: [Color.white.opacity(0.24), Color.white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.3)))
        .rotation3DEffect(.degrees(16), axis: (x: 0.15, y: 1, z: 0), perspective: 0.6)
        .shadow(color: .black.opacity(0.6), radius: 24, y: 14)
        .allowsHitTesting(false)
    }
}

/// The song playing, then Up next, on a panel turned toward the middle.
private struct QueuePanel: View {
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    var body: some View {
        let next = player.upNext
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Queue").font(JT.body(26, .bold)).foregroundColor(.white)
                Text(next.isEmpty ? "Nothing after this" : "\(next.count) up next").font(JT.body(19)).foregroundColor(JT.muted)
            }
            .padding(.bottom, 6)
            if let i = player.current {
                row(i, "Playing").padding(10).background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.14)))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.6), lineWidth: 2))
            }
            ForEach(Array(next.prefix(7).enumerated()), id: \.offset) { _, i in row(i, "Up next").padding(.horizontal, 10) }
            if next.count > 7 { Text("+\(next.count - 7) more").font(JT.body(18)).foregroundColor(JT.muted).padding(.leading, 10) }
        }
        .padding(18)
        .rotation3DEffect(.degrees(24), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .allowsHitTesting(false)
    }

    private func row(_ i: Int, _ sub: String) -> some View {
        HStack(spacing: 12) {
            Image(eraSticker(store.catalog[i].era, fallback: i)).resizable().scaledToFit().frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 0) {
                Text(store.catalog[i].name).font(JT.body(21, .semibold)).foregroundColor(.white).lineLimit(1)
                Text(sub).font(JT.body(16)).foregroundColor(JT.muted).lineLimit(1)
            }
        }
    }
}

/// The pill at the bottom: shuffle, restart, play/pause, next, the song with its progress, and your songs.
private struct ControlBar: View {
    @Binding var browsing: Bool
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared

    var body: some View {
        let p = player.palette, song = player.current.map { store.catalog[$0] }
        HStack(spacing: 26) {
            Button { player.play(store.ownedSorted.shuffled()) } label: { Image(systemName: "shuffle") }.buttonStyle(RoundButtonStyle(tint: p.a))
            Button { player.previous() } label: { Image(systemName: "backward.fill") }.buttonStyle(RoundButtonStyle(tint: p.a))
            Button { player.current == nil ? player.play(store.ownedSorted.shuffled()) : player.toggle() } label: {
                Image(systemName: player.playing ? "pause.fill" : "play.fill")
            }
            .buttonStyle(RoundButtonStyle(tint: p.a, size: 84, filled: [p.a, p.b]))
            Button { player.next() } label: { Image(systemName: "forward.fill") }.buttonStyle(RoundButtonStyle(tint: p.a))
            HStack(spacing: 16) {
                Group {
                    if let img = player.cover { Image(uiImage: img).resizable().scaledToFill() } else { Image(systemName: "music.note").foregroundColor(JT.muted) }
                }
                .frame(width: 58, height: 58).background(Color.white.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 5) {
                    Text(song?.name ?? "Nothing playing").font(JT.body(23, .semibold)).foregroundColor(.white).lineLimit(1)
                    Text(song.map(Engine.eraName) ?? "Juice WRLD").font(JT.body(18)).foregroundColor(JT.muted).lineLimit(1)
                    GeometryReader { g in
                        let f = player.length > 0 ? min(1, player.time / player.length) : 0
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.15))
                            Capsule().fill(LinearGradient(colors: [p.a, p.b], startPoint: .leading, endPoint: .trailing)).frame(width: g.size.width * f)
                                .shadow(color: p.a.opacity(0.8), radius: 5)
                        }
                    }
                    .frame(height: 5)
                }
            }
            .frame(maxWidth: .infinity)
            Button { browsing.toggle() } label: { Image(systemName: browsing ? "xmark" : "music.note.list") }.buttonStyle(RoundButtonStyle(tint: p.a))
        }
        .padding(.horizontal, 30).padding(.vertical, 14)
        .background(Capsule().fill(Color(white: 0.11).opacity(0.9)))
        .overlay(Capsule().stroke(Color.white.opacity(0.18)))
        .focusSection()
        .disabled(store.trackFor.isEmpty)
    }
}

/// Your songs, A to Z; press one to play from it. Menu on the remote closes the list.
private struct SongPicker: View {
    let close: () -> Void
    @EnvironmentObject private var store: TVStore
    var body: some View {
        let list = store.ownedSorted
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Your songs").font(JT.marker(44)).foregroundColor(JT.mist)
                Spacer()
                Text("\(list.count)").font(JT.body(24)).foregroundColor(JT.muted)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(list, id: \.self) { i in SongRow(song: i) { TVPlayer.shared.play(list, at: list.firstIndex(of: i) ?? 0) } }
                }
                .padding(20)
            }
        }
        .padding(30)
        .background(RoundedRectangle(cornerRadius: 30).fill(Color.black.opacity(0.88)))
        .overlay(RoundedRectangle(cornerRadius: 30).stroke(Color.white.opacity(0.15)))
        .focusSection()
        .onExitCommand(perform: close)
    }
}
