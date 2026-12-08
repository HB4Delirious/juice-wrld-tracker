import SwiftUI

/// The song playing, in a glass bar above the tabs, with its progress along the bottom; tap it for the full player.
struct MiniPlayer: View {
    let open: () -> Void
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    @ObservedObject private var clock = TVPlayer.shared.clock
    var body: some View {
        if let i = player.current {
            HStack(spacing: 12) {
                Artwork(song: i, side: 44, radius: 10).shadow(color: player.palette.a.opacity(0.5), radius: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.catalog[i].name).font(JT.body(15, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                    Text(Engine.eraName(store.catalog[i])).font(JT.body(12)).foregroundColor(JT.muted).lineLimit(1)
                }
                Spacer(minLength: 4)
                Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.title2).frame(width: 40, height: 40) }
                    .accessibilityLabel(player.playing ? "Pause" : "Play")
                Button { player.next() } label: { Image(systemName: "forward.fill").font(.title3).frame(width: 36, height: 40) }
                    .accessibilityLabel("Next song")
            }
            .foregroundColor(JT.mist)
            .padding(8).padding(.horizontal, 4)
            .background(alignment: .bottom) {
                // how far into the song, as a thin line in the cover's color
                GeometryReader { g in
                    Capsule().fill(player.palette.a).frame(width: g.size.width * min(1, clock.time / max(player.length, 1)), height: 3)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .padding(.horizontal, 16).padding(.bottom, 2)
            }
            .background(RoundedRectangle(cornerRadius: 20).fill(.ultraThinMaterial))
            .background(RoundedRectangle(cornerRadius: 20).fill(LinearGradient(colors: [player.palette.c.opacity(0.55), JT.night.opacity(0.7)], startPoint: .leading, endPoint: .trailing)))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(player.palette.a.opacity(0.4)))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
            .contentShape(Rectangle())
            .onTapGesture(perform: open)
            .accessibilityAddTraits(.isButton)
        }
    }
}

/// What your Apple TV is playing, with its controls, while it plays something sent from here (or anywhere).
struct TVRemoteBar: View {
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var remote = TVRemote.shared
    var body: some View {
        if let now = remote.now, let id = now.song, let i = store.catalog.firstIndex(where: { $0.id == id }) {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    Artwork(song: i, side: 44, radius: 10)
                    Image(systemName: "appletv.fill").font(.caption2).padding(3).background(Circle().fill(JT.blue)).offset(x: 5, y: 5)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.catalog[i].name).font(JT.body(15, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                    Text("On your TV").font(JT.body(12)).foregroundColor(JT.blue)
                }
                Spacer(minLength: 4)
                Button { remote.control("previous") } label: { Image(systemName: "backward.fill").frame(width: 34, height: 40) }.accessibilityLabel("Previous song on the TV")
                Button { remote.control("toggle") } label: { Image(systemName: now.playing ? "pause.fill" : "play.fill").font(.title2).frame(width: 40, height: 40) }
                    .accessibilityLabel(now.playing ? "Pause the TV" : "Play the TV")
                Button { remote.control("next") } label: { Image(systemName: "forward.fill").frame(width: 34, height: 40) }.accessibilityLabel("Next song on the TV")
            }
            .foregroundColor(JT.mist)
            .padding(8).padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 20).fill(.ultraThinMaterial))
            .background(RoundedRectangle(cornerRadius: 20).fill(JT.blue.opacity(0.18)))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(JT.blue.opacity(0.5)))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        }
    }
}

/// The Mac app's Player on the phone: deep space in the song's colors, the black hole with its spinning disc, the clock
/// over it, the line being sung under it and the control pill at the bottom. With room at the sides (a Duo opened flat,
/// an iPad) the queue and the song's details sit on panels turned toward the hole, as on the TV. Swipe down to close.
struct PhonePlayer: View {
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    @ObservedObject private var clock = TVPlayer.shared.clock
    @ObservedObject private var link = DeviceLink.shared // a TV appearing shows its Play on TV button
    @State private var scrub: Double?
    @State private var drag: CGFloat = 0
    @State private var showQueue = false
    @State private var wave: (scale: CGFloat, alpha: Double) = (1, 0) // the ring that rolls out when a new song starts
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { g in
            let panels = g.size.width > g.size.height * 1.15 && g.size.width >= 820
            VStack(spacing: 0) {
                header
                stage(panels: panels).frame(maxHeight: .infinity)
                pill.frame(maxWidth: 620)
            }
            .padding(.horizontal, 16).padding(.bottom, 10)
        }
        .background(SpaceField(palette: player.palette).ignoresSafeArea())
        .offset(y: drag)
        .gesture(DragGesture().onChanged { drag = max(0, $0.translation.height) }.onEnded { v in
            if v.translation.height > 140 { dismiss() } else { withAnimation(.spring) { drag = 0 } }
        })
        .sheet(isPresented: $showQueue) { UpNext().environmentObject(store).presentationDetents([.medium, .large]) }
        .onChange(of: player.current) { _, _ in rollWave() }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        ZStack {
            Text("Now playing").font(JT.body(14, .semibold)).foregroundColor(JT.muted)
            HStack {
                Button { dismiss() } label: { Image(systemName: "chevron.down").font(.title3.bold()).frame(width: 44, height: 44) }
                    .accessibilityLabel("Close the player")
                Spacer()
            }
        }
        .foregroundColor(JT.mist).padding(.top, 6)
    }

    /// The hole with the clock over it and the lyrics under it, sized to the room left; the panels beside it when wide.
    private func stage(panels: Bool) -> some View {
        GeometryReader { g in
            let p = player.palette, w = g.size.width, h = g.size.height
            let side = panels ? w * 0.24 : 0, mid = w - side * 2
            let hole = max(60, min(mid * 0.4, h * 0.34)), cx = w / 2, cy = h * 0.46
            let words = min(1, max(0.45, hole / 300)), below = cy + hole * 0.62 // the TV's hole is ~450 points
            ZStack {
                Circle().stroke(AngularGradient(colors: [p.a, p.b, p.c, p.a], center: .center), lineWidth: 3)
                    .frame(width: hole, height: hole).blur(radius: 2).scaleEffect(wave.scale).opacity(wave.alpha)
                    .position(x: cx, y: cy)
                MusicCore(palette: p, hole: hole, playing: player.playing).position(x: cx, y: cy)
                PlayerClock(size: hole * 0.32, glow: p.a, scale: words).position(x: cx, y: cy - hole * 0.72)
                KaraokeLine(glow: p.a, scale: words).frame(width: mid - 16, height: max(0, h - below)).position(x: cx, y: (h + below) / 2)
                if panels {
                    let s = max(0.5, side / 384) // the TV's panels are ~384 points wide
                    QueuePanel(scale: s).frame(width: side).position(x: side / 2, y: cy)
                    SongDetails(scale: s).frame(width: side).position(x: w - side / 2, y: cy)
                }
            }
        }
    }

    /// The pill at the bottom: the song, its progress, and shuffle, previous, play/pause, next and the queue.
    private var pill: some View {
        let p = player.palette, song = player.current.map { store.catalog[$0] }
        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                if let i = player.current { Artwork(song: i, side: 46, radius: 9) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(song?.name ?? "Nothing playing").font(JT.marker(20)).foregroundColor(JT.mist).lineLimit(1).minimumScaleFactor(0.6)
                    if let song { Text(Engine.eraName(song)).font(JT.body(13, .medium)).foregroundColor(p.a).lineLimit(1) }
                }
                Spacer(minLength: 0)
                ForEach(link.peers.filter { $0.kind == "tv" }, id: \.id) { tv in
                    Button {
                        TVRemote.shared.play(player.queue, at: player.index, position: clock.time, on: tv); dismiss()
                    } label: { Image(systemName: "appletv.fill").font(.title3).frame(width: 40, height: 40) }
                    .accessibilityLabel("Play on \(tv.name)")
                }
            }
            VStack(spacing: 2) {
                Slider(value: Binding(get: { scrub ?? clock.time }, set: { scrub = $0 }), in: 0...max(player.length, 1)) { editing in
                    if !editing, let s = scrub { player.seek(to: s); scrub = nil }
                }
                .tint(p.a)
                HStack { Text(clockText(scrub ?? clock.time)); Spacer(); Text("-" + clockText(player.length - (scrub ?? clock.time))) }
                    .font(JT.body(12).monospacedDigit()).foregroundColor(JT.muted)
            }
            HStack {
                Button { player.play(store.ownedSorted.shuffled()) } label: { Image(systemName: "shuffle") }.accessibilityLabel("Shuffle everything")
                Spacer()
                Button { player.previous() } label: { Image(systemName: "backward.fill") }.accessibilityLabel("Previous song")
                Spacer()
                Button { player.toggle() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 28))
                        .frame(width: 66, height: 66).background(Circle().fill(JT.mist)).foregroundColor(JT.night)
                        .shadow(color: p.a.opacity(0.6), radius: 16)
                }
                .accessibilityLabel(player.playing ? "Pause" : "Play")
                Spacer()
                Button { player.next() } label: { Image(systemName: "forward.fill") }.accessibilityLabel("Next song")
                Spacer()
                Button { showQueue = true } label: { Image(systemName: "list.bullet") }.accessibilityLabel("Up next")
            }
            .font(.system(size: 22)).foregroundColor(JT.mist).padding(.horizontal, 8)
        }
        .foregroundColor(JT.mist)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(.ultraThinMaterial))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
    }

    /// A new song: a ring in its colors rolls out from the hole.
    private func rollWave() {
        var still = Transaction(); still.disablesAnimations = true
        withTransaction(still) { wave = (1, 0.9) }
        DispatchQueue.main.async { withAnimation(.easeOut(duration: 1.6)) { wave = (2.8, 0) } }
    }

    private func clockText(_ s: Double) -> String { let t = Int(max(0, s)); return "\(t / 60):" + String(format: "%02d", t % 60) }
}

/// The queue after the song playing; tap one to jump to it.
private struct UpNext: View {
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    var body: some View {
        let next = Array(player.queue.indices.dropFirst(player.index + 1).prefix(200))
        NavigationStack {
            List {
                if next.isEmpty { Text("Nothing after this song.").foregroundColor(JT.muted) }
                ForEach(next, id: \.self) { k in
                    let i = player.queue[k]
                    Button { player.play(player.queue, at: k) } label: {
                        HStack(spacing: 12) {
                            Artwork(song: i, side: 44, radius: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.catalog[i].name).font(JT.body(15, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                                Text(Engine.eraName(store.catalog[i])).font(JT.body(12)).foregroundColor(JT.muted).lineLimit(1)
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(SkyBackground())
            .navigationTitle("Up next")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }
}
