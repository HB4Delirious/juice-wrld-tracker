import SwiftUI

// The Mac app's Player look, shared by the TV's Player and the phone's: deep space, the black hole with its spinning disc,
// the clock over it, the line being sung, and the queue and song panels. `scale` shrinks the words for a phone's screen.

/// Deep space: black, faint glows in the song's colors, and stars (the same ones every time).
struct SpaceField: View {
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
struct MusicCore: View {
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

    struct Key: Equatable { let palette: CoverPalette; let hole: CGFloat }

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
struct HalfFrame: Shape {
    let bottom: Bool
    func path(in r: CGRect) -> Path { Path(CGRect(x: r.minX, y: bottom ? r.midY : r.minY, width: r.width, height: r.height / 2)) }
}

/// The ring of bars around the hole (the last few seconds, turning with the disc) and the sparks thrown out on each beat:
/// the only part drawn fresh every frame, on the GPU.
struct Bars: View {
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
@MainActor struct CoreArt {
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
struct Sparks: View {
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
struct PlayerClock: View {
    let size: CGFloat
    let glow: Color
    var scale: CGFloat = 1 // the words' size: 1 on the TV
    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("jmm")
        f.dateFormat = f.dateFormat.replacingOccurrences(of: "a", with: "").trimmingCharacters(in: .whitespaces)
        return f
    }()
    var body: some View {
        TimelineView(.everyMinute) { ctx in
            VStack(spacing: 0) {
                Text(ctx.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())).font(JT.body(26 * scale, .semibold)).foregroundColor(JT.mist.opacity(0.85))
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
struct KaraokeLine: View {
    let glow: Color
    var big = false
    var scale: CGFloat = 1 // the words' size: 1 on the TV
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
                    Text(lines[n + 1].line).font(JT.body(30 * scale, .bold)).foregroundColor(.white.opacity(0.32)).lineLimit(1).blur(radius: 1)
                }
            } else if player.current == nil {
                Text("Press play").foregroundColor(.white.opacity(0.5))
            }
        }
        .font(JT.body((big ? 78 : 54) * scale, .heavy))
        .lineLimit(2)
        .minimumScaleFactor(0.6)
        .multilineTextAlignment(.center)
        .shadow(color: .black.opacity(0.7), radius: 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.easeOut(duration: 0.3), value: lines.lastIndex(where: { $0.at <= clock.time + 0.1 }))
        .task(id: player.current) {
            lines = []
            guard let i = player.current else { return }
            let found = await store.details(i).lyrics
            if !Task.isCancelled { lines = found } // a skipped song's fetch ends late, with nothing
        }
        .allowsHitTesting(false)
    }
}

/// The song playing, then Up next, on a panel turned toward the middle.
struct QueuePanel: View {
    var scale: CGFloat = 1 // the words' size: 1 on the TV
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    var body: some View {
        let next = player.upNext
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Queue").font(JT.marker(32 * scale)).foregroundColor(.white)
                Text(next.isEmpty ? "Nothing after this" : "\(next.count) up next").font(JT.body(19 * scale)).foregroundColor(JT.muted)
            }
            .padding(.bottom, 6)
            if let i = player.current {
                row(i, "Playing").padding(10).background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.14)))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.6), lineWidth: 2))
            }
            ForEach(Array(next.prefix(4).enumerated()), id: \.offset) { _, i in row(i, "Up next").padding(.horizontal, 10) }
            if next.count > 4 { Text("+\(next.count - 4) more").font(JT.body(18 * scale)).foregroundColor(JT.muted).padding(.leading, 10) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .rotation3DEffect(.degrees(18), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .allowsHitTesting(false)
    }

    private func row(_ i: Int, _ sub: String) -> some View {
        HStack(spacing: 12) {
            Artwork(song: i, side: 48 * scale, radius: 9 * scale)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.catalog[i].name).font(JT.body(22 * scale, .semibold)).foregroundColor(.white).lineLimit(1)
                Text(sub).font(JT.body(16 * scale)).foregroundColor(JT.muted).lineLimit(1)
            }
        }
    }
}

/// What's known about the song playing, on a panel turned toward the middle (the queue's mirror image).
struct SongDetails: View {
    var scale: CGFloat = 1 // the words' size: 1 on the TV
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("This song").font(JT.marker(32 * scale)).foregroundColor(.white)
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
                Text("Play something and its era, recording date and producers show here.").font(JT.body(22 * scale)).foregroundColor(JT.muted)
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
            Text(label.uppercased()).font(JT.body(15 * scale, .bold)).kerning(1.5).foregroundColor(player.palette.a.opacity(0.9))
            Text(value).font(JT.body(21 * scale, .semibold)).foregroundColor(.white).lineLimit(2)
        }
    }
}
