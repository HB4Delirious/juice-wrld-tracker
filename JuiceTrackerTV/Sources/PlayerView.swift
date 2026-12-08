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
