import GameController
import SwiftUI

// The Mac app's Player on the TV, spread over the whole screen: deep space in the song's colors, the black hole with its
// spinning disc in the middle and the clock over it, the line being sung under it, the queue on a panel turned toward
// the middle on the left, the song's details on one on the right, and the control pill at the bottom (which shows the
// cover and title, so nothing repeats them). Your songs slide in from the right.
//
// Party mode (the sparkles button) clears everything but the hole, grown big, and the lyrics under it, while the next
// songs' covers drift by. Any click brings the controls back for a few seconds; Menu leaves party mode.

struct PlayerScreen: View {
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    @State private var browsing = false
    @AppStorage("playerPanels") private var panels = true // the queue and the song's details at the sides
    @State private var wave: (scale: CGFloat, alpha: Double) = (1, 0) // the ring that rolls out when a new song starts
    @State private var party = ProcessInfo.processInfo.arguments.contains("-party") // -party: start in party mode (screenshots)
    @State private var awake = true // party mode: the controls are showing
    @State private var poke = 0 // party mode: bumped by any remote input, so the controls fade a few seconds after the last

    var body: some View {
        let palette = player.palette
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let hole = party ? h * 0.56 : min(w * 0.235, h * 0.42), cx = w / 2, cy = h * (party ? 0.44 : 0.4)
            ZStack {
                if party { Drift(songs: Array(player.upNext.prefix(5)), size: g.size, playing: player.playing).transition(.opacity) }
                Circle().stroke(AngularGradient(colors: [palette.a, palette.b, palette.c, palette.a], center: .center), lineWidth: 4)
                    .frame(width: hole, height: hole).blur(radius: 2).scaleEffect(wave.scale).opacity(wave.alpha)
                    .position(x: cx, y: cy)
                MusicCore(palette: palette, hole: hole, playing: player.playing, party: party).position(x: cx, y: cy)
                if !party { PlayerClock(size: hole * 0.32, glow: palette.a).position(x: cx, y: cy - hole * 0.68).transition(.opacity) }
                KaraokeLine(glow: palette.a, big: party).frame(width: party ? w * 0.8 : min(w * 0.6, 1200), height: 170)
                    .position(x: cx, y: cy + hole * (party ? 0.7 : 0.78))
                if panels && !party {
                    QueuePanel().frame(width: w * 0.2).position(x: w * 0.12, y: cy + 10).transition(.move(edge: .leading).combined(with: .opacity))
                    SongDetails().frame(width: w * 0.2).position(x: w * 0.88, y: cy + 10).transition(.move(edge: .trailing).combined(with: .opacity))
                }
                if !party || awake {
                    ControlBar(browsing: $browsing, panels: $panels, party: $party).frame(width: min(w - 240, 1320)).position(x: cx, y: h - 70)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if party && !awake { // takes the first click so it only wakes the controls
                    Button { awake = true } label: { Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity) }
                        .buttonStyle(Bare())
                        .onMoveCommand { _ in awake = true }
                        .onPlayPauseCommand { player.toggle(); awake = true }
                }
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
            .animation(.easeInOut(duration: 0.35), value: panels)
            .animation(.easeInOut(duration: 0.6), value: party)
            .animation(.easeInOut(duration: 0.4), value: awake)
            .onExitCommand(perform: party ? { party = false } : nil)
        }
        .background(SpaceField(palette: palette).ignoresSafeArea())
        .onChange(of: player.current) { _, _ in rollWave() }
        // no screensaver while music plays here; it comes back when the music stops or you leave the Player tab
        .onChange(of: player.playing, initial: true) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; listen(false) }
        .onChange(of: party, initial: true) { _, on in
            awake = !on; browsing = false; listen(on)
        }
        .task(id: party && awake && !browsing ? poke : -1) { // the controls fade after 5 quiet seconds
            guard party && awake && !browsing else { return }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled { awake = false }
        }
    }

    /// Party mode: any touch or click on the remote counts as input (buttons swallow clicks before SwiftUI sees them).
    private func listen(_ on: Bool) {
        for c in GCController.controllers() {
            c.microGamepad?.valueChangedHandler = on ? { _, _ in MainActor.assumeIsolated { poke &+= 1 } } : nil
        }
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
            RadialGradient(colors: [palette.b.opacity(0.16), .clear], center: UnitPoint(x: 0.82, y: 0.12), startRadius: 0, endRadius: 900)
            RadialGradient(colors: [palette.a.opacity(0.12), .clear], center: UnitPoint(x: 0.12, y: 0.88), startRadius: 0, endRadius: 900)
            Stars()
        }
    }
}

/// Everything that moves with the music, drawn each frame from one reading of the meter so it all moves together: the
/// glow swelling behind the hole, rings and sparks sent out on the beat, a ring of bars tracing the last few seconds, and
/// the hole itself (its ring pulsing with the bass, its rim flashing on the beat, its disc spinning faster as it gets louder).
///
/// To keep the TV cool, every blurred or gradient piece is drawn once per song into a picture (`CoreArt`); a frame only
/// moves, scales and fades those pictures, plus one small canvas for the bars and sparks. The frame clock stops a moment
/// after the music does.
private struct MusicCore: View {
    let palette: CoverPalette
    let hole: CGFloat
    let playing: Bool
    var party = false // more of everything: sparks, rings, glow, and the glow drifts through the cover's colors
    @State private var art: CoreArt?
    @State private var asleep = false

    var body: some View {
        ZStack {
            if let art {
                TimelineView(.animation(paused: asleep)) { ctx in
                    frame(LevelMeter.shared.read(at: ctx.date), art, ctx.date)
                }
                .transition(.opacity)
            }
        }
        .frame(width: hole * 2.6, height: hole * 2.6)
        .allowsHitTesting(false)
        .task(id: Key(palette: palette, hole: hole)) { withAnimation(.easeInOut(duration: 0.6)) { art = CoreArt(palette: palette, hole: hole) } }
        .task(id: playing) {
            if playing { asleep = false; return }
            try? await Task.sleep(nanoseconds: 1_200_000_000) // let everything settle before the clock stops
            if !Task.isCancelled { asleep = true }
        }
    }

    private struct Key: Equatable { let palette: CoverPalette; let hole: CGFloat }

    private func frame(_ m: LevelMeter.Reading, _ art: CoreArt, _ now: Date) -> some View {
        let bass = CGFloat(m.bass), level = CGFloat(m.level), more: CGFloat = party ? 1 : 0
        let flash = m.beats.last.map { max(0, 1 - $0.age / 0.3) } ?? 0 // the rim lights up right on the beat
        let spin = Angle.degrees(-m.spin)
        // party: crossfade the glow from one cover color to the next, 12 s each; otherwise only the first
        let phase = party ? (now.timeIntervalSinceReferenceDate / 12).truncatingRemainder(dividingBy: 3) : 0
        let from = Int(phase), mix = phase - Double(from), glowAlpha = min(1, 0.2 + 0.2 * Double(more) + 0.8 * Double(level))
        return ZStack {
            ForEach(party ? [from, (from + 1) % 3] : [0], id: \.self) { k in
                art.glows[k].resizable().frame(width: hole * 5, height: hole * 5)
                    .scaleEffect(1 + (0.3 + 0.25 * more) * bass).opacity(glowAlpha * (k == from ? 1 - mix : mix))
            }
            ForEach(m.beats.indices, id: \.self) { k in
                let t = m.beats[k].age / 1.6
                art.beat.resizable().frame(width: hole * 1.2, height: hole * 1.2)
                    .scaleEffect(1 + (1.7 + 1.3 * more) * t).opacity(0.85 * pow(1 - t, 1.5))
            }
            Bars(reading: m, palette: palette, hole: hole, party: party).frame(width: hole * 2.3, height: hole * 2.3)
            disc(art, near: false, spin: spin, level: level)
            art.ring.resizable().frame(width: hole * 1.4, height: hole * 1.4)
                .scaleEffect(1 + 0.12 * bass).opacity(0.4 + 0.6 * Double(bass))
            art.halo.resizable().frame(width: hole * 1.9, height: hole * 1.9)
                .scaleEffect(1 + 0.22 * bass).opacity(0.45 + 0.55 * Double(level))
            art.hole.resizable().frame(width: hole * 1.3, height: hole * 1.3)
            art.rim.resizable().frame(width: hole * 1.3, height: hole * 1.3).opacity(flash)
            disc(art, near: true, spin: spin, level: level)
        }
        .scaleEffect(1 + 0.03 * bass + 0.025 * flash) // the whole thing punches with the kick
    }

    /// The tilted disc around the hole: its far half behind the hole, its near half in front.
    private func disc(_ art: CoreArt, near: Bool, spin: Angle, level: CGFloat) -> some View {
        let span = hole * 2.5
        return ZStack {
            art.disc.resizable().frame(width: span, height: span).opacity(0.75 + 0.25 * Double(level))
            art.sparks.resizable().frame(width: span, height: span).rotationEffect(spin * (90.0 / 41.0)) // the inner sparks orbit faster
        }
        .rotationEffect(spin)
        .scaleEffect(1 + 0.05 * level)
        .scaleEffect(x: 1, y: 0.24)
        .rotationEffect(.degrees(-8))
        .frame(width: hole * 2.6, height: hole * 2.6)
        .clipShape(HalfFrame(bottom: near))
    }
}

/// The top or bottom half of a frame (clipping is cheap; a mask would draw offscreen every frame).
private struct HalfFrame: Shape {
    let bottom: Bool
    func path(in r: CGRect) -> Path { Path(CGRect(x: r.minX, y: bottom ? r.midY : r.minY, width: r.width, height: r.height / 2)) }
}

/// The ring of bars around the hole (the last few seconds, turning with the disc) and the sparks thrown out on each beat:
/// the only part drawn fresh every frame, on the GPU.
private struct Bars: View {
    let reading: LevelMeter.Reading
    let palette: CoverPalette
    let hole: CGFloat
    var party = false
    var body: some View {
        Canvas { g, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            drawBars(&g, c)
            drawSparks(&g, c)
        }
        .drawingGroup()
    }

    // split out of the Canvas closure: as one expression it timed out the type checker on CI
    private func drawBars(_ g: inout GraphicsContext, _ c: CGPoint) {
        let m = reading, n = m.history.count, turn = CGFloat(-m.spin * .pi / 180)
        for k in 0..<n {
            let v = CGFloat(m.history[(k + n - 1) % n])
            let a: CGFloat = CGFloat(k) / CGFloat(n) * 2 * .pi + turn - .pi / 2
            let r0: CGFloat = hole * 0.58, r1: CGFloat = r0 + 4 + v * hole * 0.16
            var bar = Path()
            bar.move(to: CGPoint(x: c.x + cos(a) * r0, y: c.y + sin(a) * r0))
            bar.addLine(to: CGPoint(x: c.x + cos(a) * r1, y: c.y + sin(a) * r1))
            let color: Color = (k % 2 == 0 ? palette.a : palette.b).opacity(0.25 + 0.6 * Double(v))
            g.stroke(bar, with: .color(color), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        }
    }

    // sparks: each beat throws a burst from the rim that flies out and fades within a second
    private func drawSparks(_ g: inout GraphicsContext, _ c: CGPoint) {
        let colors: [Color] = [palette.a, palette.b, Color.white]
        let count = party ? 36 : 16, reach: Double = party ? 0.9 : 0.55
        for beat in reading.beats where beat.age < 1 {
            var seed = beat.seed
            func next() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(UInt64(1) << 53) }
            let t: Double = beat.age, ease: Double = 1 - pow(1 - t, 3)
            for k in 0..<count {
                let a = CGFloat(next() * 2 * .pi), speed: Double = 0.5 + next() * 0.5
                let d = CGFloat((3 + next() * 4) * (1 - t))
                let r: CGFloat = hole * CGFloat(0.56 + reach * speed * ease)
                let dot = CGRect(x: c.x + cos(a) * r - d / 2, y: c.y + sin(a) * r - d / 2, width: d, height: d)
                g.fill(Path(ellipseIn: dot), with: .color(colors[k % 3].opacity(1 - t)))
            }
        }
    }
}

/// The player's glows, rings, hole and disc in the song's colors, drawn once into pictures so a frame only has to move them.
@MainActor private struct CoreArt {
    let glows: [Image] // the glow led by each of the cover's three colors (party mode cycles them)
    let beat, ring, halo, hole, rim, disc, sparks: Image

    init(palette p: CoverPalette, hole s: CGFloat) {
        func draw<V: View>(_ side: CGFloat, scale: CGFloat, _ v: V) -> Image {
            let r = ImageRenderer(content: v.frame(width: side, height: side))
            r.scale = scale
            return Image(uiImage: r.uiImage ?? UIImage())
        }
        let rainbow = AngularGradient(colors: [p.a, p.b, p.c, p.a], center: .center)
        // soft, so a quarter of the pixels is plenty
        glows = [(p.a, p.b), (p.b, p.c), (p.c, p.a)].map { lead, edge in
            draw(s * 5, scale: 0.25, Circle().fill(RadialGradient(colors: [lead.opacity(0.42), edge.opacity(0.16), .clear], center: .center, startRadius: s * 0.4, endRadius: s * 2.3)))
        }
        halo = draw(s * 1.9, scale: 0.5, Circle().fill(RadialGradient(colors: [p.b.opacity(0.9), p.b.opacity(0.35), .clear], center: .center, startRadius: s * 0.46, endRadius: s * 0.92)))
        beat = draw(s * 1.2, scale: 1, Circle().stroke(rainbow, lineWidth: 5).frame(width: s * 1.12, height: s * 1.12).blur(radius: 1.5))
        ring = draw(s * 1.4, scale: 1, Circle().stroke(rainbow, lineWidth: s * 0.07).frame(width: s * 1.1, height: s * 1.1).blur(radius: s * 0.03))
        hole = draw(s * 1.3, scale: 2, ZStack {
            Circle().fill(Color.black).frame(width: s, height: s)
            Circle().stroke(Color.white.opacity(0.95), lineWidth: 3).frame(width: s, height: s).shadow(color: .white.opacity(0.7), radius: 12)
        })
        rim = draw(s * 1.3, scale: 1, ZStack {
            Circle().stroke(Color.white, lineWidth: 10).frame(width: s, height: s).blur(radius: 9)
            Circle().stroke(Color.white, lineWidth: 3).frame(width: s, height: s)
        })
        disc = draw(s * 2.5, scale: 1.5, ZStack {
            Circle().stroke(AngularGradient(colors: [p.a, p.b.opacity(0.35), p.c, p.a.opacity(0.3), p.b, p.a], center: .center), lineWidth: s * 0.2)
                .frame(width: s * 1.95, height: s * 1.95).blur(radius: s * 0.035)
            Circle().stroke(AngularGradient(colors: [.white.opacity(0.8), p.a.opacity(0.2), .white.opacity(0.55), p.b.opacity(0.2), .white.opacity(0.8)], center: .center),
                            lineWidth: s * 0.04)
                .frame(width: s * 1.55, height: s * 1.55).blur(radius: s * 0.01)
            Circle().stroke(p.c.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [2, 16])).frame(width: s * 2.35, height: s * 2.35)
        })
        sparks = draw(s * 2.5, scale: 1.5, Sparks(colors: [p.a, p.b, .white]))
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
    var big = false
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    @ObservedObject private var clock = TVPlayer.shared.clock
    @State private var lines: [Engine.LrcLine] = []

    var body: some View {
        VStack(spacing: 14) {
            if !lines.isEmpty, let n = lines.lastIndex(where: { $0.at <= clock.time + 0.1 }) {
                let words = lines[n].line.split(separator: " ").map(String.init)
                let (lit, singing) = Engine.litWords(lines, n, at: clock.time)
                (words.isEmpty ? Text("♪") : words.enumerated().reduce(Text("")) { line, w in
                    line + Text((w.offset == 0 ? "" : " ") + w.element)
                        .foregroundColor(w.offset == lit - 1 && singing ? glow : w.offset < lit ? .white : .white.opacity(0.28))
                })
                .shadow(color: glow.opacity(0.55), radius: 14)
                .id(n).transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                if n + 1 < lines.count {
                    Text(lines[n + 1].line).font(JT.body(30, .bold)).foregroundColor(.white.opacity(0.32)).lineLimit(1).blur(radius: 1)
                }
            } else if player.current == nil {
                Text("Press play").foregroundColor(.white.opacity(0.5))
            }
        }
        .font(JT.body(big ? 78 : 54, .heavy))
        .lineLimit(2)
        .minimumScaleFactor(0.6)
        .multilineTextAlignment(.center)
        .shadow(color: .black.opacity(0.7), radius: 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.easeOut(duration: 0.3), value: lines.lastIndex(where: { $0.at <= clock.time + 0.1 }))
        .task(id: player.current) { lines = []; if let i = player.current { lines = await store.details(i).lyrics } }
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
                Text("Queue").font(JT.marker(32)).foregroundColor(.white)
                Text(next.isEmpty ? "Nothing after this" : "\(next.count) up next").font(JT.body(19)).foregroundColor(JT.muted)
            }
            .padding(.bottom, 6)
            if let i = player.current {
                row(i, "Playing").padding(10).background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.14)))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.6), lineWidth: 2))
            }
            ForEach(Array(next.prefix(4).enumerated()), id: \.offset) { _, i in row(i, "Up next").padding(.horizontal, 10) }
            if next.count > 4 { Text("+\(next.count - 4) more").font(JT.body(18)).foregroundColor(JT.muted).padding(.leading, 10) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .rotation3DEffect(.degrees(18), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .allowsHitTesting(false)
    }

    private func row(_ i: Int, _ sub: String) -> some View {
        HStack(spacing: 12) {
            Artwork(song: i, side: 48, radius: 9)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.catalog[i].name).font(JT.body(22, .semibold)).foregroundColor(.white).lineLimit(1)
                Text(sub).font(JT.body(16)).foregroundColor(JT.muted).lineLimit(1)
            }
        }
    }
}

/// What's known about the song playing, on a panel turned toward the middle (the queue's mirror image).
private struct SongDetails: View {
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("This song").font(JT.marker(32)).foregroundColor(.white)
            if let i = player.current {
                let s = store.catalog[i], plays = store.plays(i)
                fact("Era", Engine.eraName(s))
                let with = s.artists.split(whereSeparator: { ",&".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !Engine.hasArtist($0) }
                if Engine.hasValue(s.recordDates) { fact("Recorded", plain(s.recordDates)) }
                if Engine.hasValue(s.producers) { fact("Produced by", s.producers) }
                if !with.isEmpty { fact("With", with.joined(separator: ", ")) }
                if Engine.isReleased(s) { fact("Released", Engine.hasValue(s.release) ? plain(s.release) : "Yes") }
                else if Engine.hasValue(s.leakDate) { fact("Leaked", plain(s.leakDate)) }
                else { fact("Unreleased", s.category) }
                if plays > 0 { fact("Plays", "\(plays) on Plex") }
            } else {
                Text("Play something and its era, recording date and producers show here.").font(JT.body(22)).foregroundColor(JT.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .rotation3DEffect(.degrees(-18), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .animation(.easeOut(duration: 0.3), value: player.current)
        .allowsHitTesting(false)
    }

    /// "Recorded June 6-7, 2018." → "June 6-7, 2018": the site's lead word repeats the label.
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: #"^\s*(recorded|surfaced|leaked|released)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased()).font(JT.body(15, .bold)).kerning(1.5).foregroundColor(player.palette.a.opacity(0.9))
            Text(value).font(JT.body(21, .semibold)).foregroundColor(.white).lineLimit(2)
        }
    }
}

/// The pill at the bottom: shuffle, restart, play/pause, next, the song with its progress, and your songs.
private struct ControlBar: View {
    @Binding var browsing: Bool
    @Binding var panels: Bool
    @Binding var party: Bool
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    @State private var scrub: Double? // where you've wheeled to while scrubbing; nil when not

    var body: some View {
        let p = player.palette, song = player.current.map { store.catalog[$0] }
        let small = RoundButtonStyle(tint: p.a, size: 52), scrubbing = scrub != nil
        HStack(spacing: 20) {
            Button { player.play(store.ownedSorted.shuffled()) } label: { Image(systemName: "shuffle") }.buttonStyle(small).disabled(scrubbing)
            Button { player.previous() } label: { Image(systemName: "backward.fill") }.buttonStyle(small).disabled(scrubbing)
            Button { player.current == nil ? player.play(store.ownedSorted.shuffled()) : player.toggle() } label: {
                Image(systemName: player.playing ? "pause.fill" : "play.fill")
            }
            .buttonStyle(RoundButtonStyle(tint: p.a, size: 68, filled: [p.a, JT.lavender])).disabled(scrubbing)
            Button { player.next() } label: { Image(systemName: "forward.fill") }.buttonStyle(small).disabled(scrubbing)
            Button { scrubbing ? commit() : startScrub() } label: { HStack(spacing: 14) {
                Group {
                    if let img = player.cover { Image(uiImage: img).resizable().scaledToFill() } else { Image(systemName: "music.note").foregroundColor(JT.muted) }
                }
                .frame(width: 48, height: 48).background(Color.white.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.15)))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        if let scrub {
                            Text("\(clock(scrub)) / \(clock(player.length))").font(JT.body(21, .bold)).foregroundColor(JT.mist).monospacedDigit()
                            Text("Circle the ring · press to play from here").font(JT.body(16)).foregroundColor(JT.muted).lineLimit(1)
                        } else {
                            Text(song?.name ?? "Nothing playing").font(JT.body(21, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                            Text(song.map(Engine.eraName) ?? "Juice WRLD").font(JT.marker(17)).foregroundColor(JT.lavender).lineLimit(1).layoutPriority(1)
                        }
                    }
                    Progress(palette: p, at: scrub).frame(height: scrubbing ? 8 : 4)
                }
            } }
            .buttonStyle(ScrubStyle(tint: p.a, active: scrubbing))
            .frame(maxWidth: .infinity)
            Button { panels.toggle() } label: { Image(systemName: panels ? "rectangle.center.inset.filled" : "rectangle.split.3x1") }.buttonStyle(small).disabled(scrubbing)
            Button { browsing.toggle() } label: { Image(systemName: browsing ? "xmark" : "music.note.list") }.buttonStyle(small).disabled(scrubbing)
            Button { party.toggle() } label: { Image(systemName: party ? "sparkles.slash" : "sparkles") }.buttonStyle(small).disabled(scrubbing)
        }
        .padding(.horizontal, 22).padding(.vertical, 10)
        // the app's night glass: deep purple under a frosted sheen, edged in lavender and the song's color
        .background(
            Capsule().fill(LinearGradient(colors: [JT.night.opacity(0.88), Color(red: 40 / 255, green: 14 / 255, blue: 76 / 255).opacity(0.88)], startPoint: .leading, endPoint: .trailing))
                .overlay(Capsule().fill(LinearGradient(colors: [Color.white.opacity(0.1), Color.white.opacity(0.02)], startPoint: .top, endPoint: .bottom)))
                .shadow(color: p.a.opacity(0.35), radius: 24, y: 6)
        )
        .overlay(Capsule().stroke(LinearGradient(colors: [JT.lavender.opacity(0.55), p.a.opacity(0.4), JT.lavender.opacity(0.2)], startPoint: .leading, endPoint: .trailing), lineWidth: 1.5))
        .focusSection()
        .disabled(store.trackFor.isEmpty)
        .onMoveCommand { dir in // while scrubbing, a click on the ring's left or right jumps 10 seconds
            guard let s = scrub else { return }
            if dir == .left { scrub = max(0, s - 10) } else if dir == .right { scrub = min(player.length, s + 10) }
        }
        .onExitCommand(perform: scrubbing ? { scrub = nil } : nil) // Menu leaves the song where it was
        .animation(.easeOut(duration: 0.2), value: scrubbing)
        .onChange(of: player.current) { _, _ in scrub = nil; RingWheel.shared.onTurn = nil }
    }

    /// Press the song in the bar: the ring now scrubs it, and the other buttons step aside so swipes stay here.
    private func startScrub() {
        guard player.current != nil, player.length > 0 else { return }
        scrub = player.time
        let perTurn = max(30, player.length / 3) // seconds for one full circle of the thumb
        RingWheel.shared.onTurn = { radians in
            guard let s = scrub else { return }
            scrub = min(player.length, max(0, s + radians / (2 * .pi) * perTurn))
        }
    }

    private func commit() {
        if let scrub { player.seek(to: scrub) }
        scrub = nil; RingWheel.shared.onTurn = nil
    }

    private func clock(_ seconds: Double) -> String { String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60) }
}

/// The song in the bar as a button: lit when the remote is on it, ringed in the song's color while scrubbing.
private struct ScrubStyle: ButtonStyle {
    let tint: Color
    let active: Bool
    func makeBody(configuration: Configuration) -> some View { Look(configuration: configuration, tint: tint, active: active) }
    private struct Look: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        let active: Bool
        @Environment(\.isFocused) private var focused
        var body: some View {
            configuration.label
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Color.white.opacity(active ? 0.14 : focused ? 0.1 : 0)))
                .overlay(Capsule().stroke(active ? tint : focused ? Color.white.opacity(0.35) : .clear, lineWidth: active ? 2 : 1))
                .shadow(color: tint.opacity(active ? 0.7 : 0), radius: 12)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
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

/// How far through the song, under its title; the only part of the pill that watches the clock.
private struct Progress: View {
    let palette: CoverPalette
    var at: Double? // a scrub position to show instead of where the song is
    @ObservedObject private var clock = TVPlayer.shared.clock
    var body: some View {
        GeometryReader { g in
            let length = TVPlayer.shared.length, f = length > 0 ? min(1, (at ?? clock.time) / length) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15))
                Capsule().fill(LinearGradient(colors: [palette.a, palette.b], startPoint: .leading, endPoint: .trailing)).frame(width: g.size.width * f)
                    .shadow(color: palette.a.opacity(0.8), radius: 5)
            }
        }
    }
}

/// A button that draws only its label (the invisible party-mode catcher).
private struct Bare: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// Party mode: the next songs' covers drifting slowly across the dark, each in its own lane.
private struct Drift: View {
    let songs: [Int]
    let size: CGSize
    let playing: Bool
    private static let lanes: [Double] = [0.14, 0.84, 0.3, 0.68, 0.5]
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing)) { ctx in // slow, so 30 fps is plenty
            let t = ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(Array(songs.enumerated()), id: \.offset) { k, i in
                    let f = (t / 90 + Double(k) / Double(songs.count)).truncatingRemainder(dividingBy: 1), side: CGFloat = 200
                    let x = k % 2 == 0 ? f : 1 - f // every other lane drifts the other way
                    Artwork(song: i, side: side)
                        .rotationEffect(.degrees(sin(t / 7 + Double(k)) * 8))
                        .opacity(0.32)
                        .position(x: -side + x * (size.width + 2 * side), y: size.height * Self.lanes[k] + sin(t / 5 + Double(k) * 2) * 30)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
