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

/// The full player: the cover glowing in its own colors with the music over a blur of itself, the lyric being sung, a
/// scrub bar, controls and what's up next. Side by side when the window is wider than tall (a turned phone, an opened
/// Duo), stacked otherwise; the cover takes whatever room there is. Swipe down or tap the chevron to close.
struct PhonePlayer: View {
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    @ObservedObject private var clock = TVPlayer.shared.clock
    @ObservedObject private var link = DeviceLink.shared // a TV appearing shows its Play on TV button
    @State private var lines: [Engine.LrcLine] = []
    @State private var scrub: Double?
    @State private var drag: CGFloat = 0
    @State private var showQueue = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let p = player.palette
        GeometryReader { g in
            let wide = g.size.width > g.size.height * 1.15
            // stacked, the controls need about 440 points of height; the cover takes what's left (never under 120)
            let side = wide ? min(g.size.height - 120, g.size.width * 0.42) : max(120, min(g.size.width - 56, g.size.height - 440))
            VStack(spacing: 0) {
                header
                if let i = player.current {
                    if wide {
                        HStack(spacing: 40) {
                            cover(i, side: side)
                            controls(i).frame(maxWidth: 460)
                        }
                        .frame(maxHeight: .infinity)
                    } else {
                        VStack(spacing: 18) {
                            Spacer(minLength: 0)
                            cover(i, side: side)
                            Spacer(minLength: 0)
                            controls(i)
                        }
                        .frame(maxWidth: 520).frame(maxHeight: .infinity)
                    }
                } else {
                    Spacer()
                }
            }
            .padding(.horizontal, 28).padding(.bottom, 12)
            .frame(width: g.size.width, height: g.size.height)
        }
        .background { backdrop(p) }
        .offset(y: drag)
        .gesture(DragGesture().onChanged { drag = max(0, $0.translation.height) }.onEnded { v in
            if v.translation.height > 140 { dismiss() } else { withAnimation(.spring) { drag = 0 } }
        })
        .sheet(isPresented: $showQueue) { UpNext().environmentObject(store).presentationDetents([.medium, .large]) }
        .task(id: player.current) { lines = []; if let i = player.current { lines = await store.details(i).lyrics } }
    }

    private var header: some View {
        HStack {
            Button { dismiss() } label: { Image(systemName: "chevron.down").font(.title3.bold()).frame(width: 44, height: 44) }
                .accessibilityLabel("Close the player")
            Spacer()
            Text("Now playing").font(JT.body(14, .semibold)).foregroundColor(JT.muted)
            Spacer()
            Button { showQueue = true } label: { Image(systemName: "list.bullet").font(.title3.bold()).frame(width: 44, height: 44) }
                .accessibilityLabel("Up next")
        }
        .foregroundColor(JT.mist).padding(.top, 6)
    }

    /// The cover breathing with the loudness; the frame clock stops when the music does.
    private func cover(_ i: Int, side: CGFloat) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !player.playing)) { ctx in
            let m = LevelMeter.shared.read(at: ctx.date)
            Artwork(song: i, side: side, radius: side * 0.09)
                .shadow(color: player.palette.a.opacity(0.4 + Double(m.level) * 0.5), radius: 20 + CGFloat(m.bass) * 40)
                .shadow(color: player.palette.b.opacity(0.3), radius: 60)
                .scaleEffect(player.playing ? 1 + CGFloat(m.bass) * 0.04 : 0.92)
                .animation(.spring(duration: 0.4), value: player.playing)
        }
        .frame(width: side, height: side)
    }

    private func controls(_ i: Int) -> some View {
        let p = player.palette
        return VStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(store.catalog[i].name).font(JT.marker(30)).foregroundColor(JT.mist).lineLimit(1).minimumScaleFactor(0.6).fixedSize(horizontal: false, vertical: true)
                Text(Engine.eraName(store.catalog[i])).font(JT.body(16, .medium)).foregroundColor(p.a)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            lyric(p.a).frame(maxWidth: .infinity, minHeight: 58)
            VStack(spacing: 4) {
                Slider(value: Binding(get: { scrub ?? clock.time }, set: { scrub = $0 }), in: 0...max(player.length, 1)) { editing in
                    if !editing, let s = scrub { player.seek(to: s); scrub = nil }
                }
                .tint(p.a)
                HStack { Text(clockText(scrub ?? clock.time)); Spacer(); Text("-" + clockText(player.length - (scrub ?? clock.time))) }
                    .font(JT.body(12).monospacedDigit()).foregroundColor(JT.muted)
            }
            HStack {
                Button { player.previous() } label: { Image(systemName: "backward.fill") }.accessibilityLabel("Previous song")
                Spacer()
                Button { player.toggle() } label: {
                    Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.system(size: 34))
                        .frame(width: 84, height: 84).background(Circle().fill(JT.mist)).foregroundColor(JT.night)
                        .shadow(color: p.a.opacity(0.6), radius: 18)
                }
                .accessibilityLabel(player.playing ? "Pause" : "Play")
                Spacer()
                Button { player.next() } label: { Image(systemName: "forward.fill") }.accessibilityLabel("Next song")
            }
            .font(.system(size: 30)).foregroundColor(JT.mist).padding(.horizontal, 20)
            ForEach(link.peers.filter { $0.kind == "tv" }, id: \.id) { tv in
                Button {
                    TVRemote.shared.play(player.queue, at: player.index, position: clock.time, on: tv); dismiss()
                } label: { Label("Play on \(tv.name)", systemImage: "appletv.fill").font(JT.body(15, .semibold)) }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(p.a)
            }
        }
    }

    /// A big blur of the cover in its own colors, darkened so the words read.
    private func backdrop(_ p: CoverPalette) -> some View {
        ZStack {
            JT.night
            if let cover = player.cover {
                Image(uiImage: cover).resizable().scaledToFill().blur(radius: 70).opacity(0.65).transition(.opacity)
            }
            LinearGradient(colors: [p.c.opacity(0.35), JT.night.opacity(0.55), JT.night.opacity(0.9)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.5), value: player.current)
    }

    @ViewBuilder private func lyric(_ glow: Color) -> some View {
        if let n = lines.lastIndex(where: { $0.at <= clock.time + 0.1 }) {
            Text(lines[n].line.isEmpty ? "♪" : lines[n].line)
                .font(JT.body(22, .heavy)).foregroundColor(.white).shadow(color: glow.opacity(0.6), radius: 10)
                .multilineTextAlignment(.leading).lineLimit(2).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(n).transition(.opacity)
                .animation(.easeOut(duration: 0.3), value: n)
        }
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
