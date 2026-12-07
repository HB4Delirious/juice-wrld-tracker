import SwiftUI

/// The song playing, in a bar above the tabs; tap it for the full player.
struct MiniPlayer: View {
    let open: () -> Void
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    var body: some View {
        if let i = player.current {
            HStack(spacing: 12) {
                Artwork(song: i, side: 44, radius: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.catalog[i].name).font(JT.body(15, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                    Text(Engine.eraName(store.catalog[i])).font(JT.body(12)).foregroundColor(JT.muted).lineLimit(1)
                }
                Spacer()
                Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.title3) }
                Button { player.next() } label: { Image(systemName: "forward.fill").font(.title3) }
            }
            .foregroundColor(JT.mist)
            .padding(8).padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(red: 40 / 255, green: 18 / 255, blue: 80 / 255).opacity(0.92)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(JT.lavender.opacity(0.45)))
            .contentShape(Rectangle())
            .onTapGesture(perform: open)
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
                Image(systemName: "appletv.fill").foregroundColor(JT.lavender)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.catalog[i].name).font(JT.body(15, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                    Text("On your TV").font(JT.body(12)).foregroundColor(JT.muted)
                }
                Spacer()
                Button { remote.control("previous") } label: { Image(systemName: "backward.fill") }
                Button { remote.control("toggle") } label: { Image(systemName: now.playing ? "pause.fill" : "play.fill").font(.title3) }
                Button { remote.control("next") } label: { Image(systemName: "forward.fill") }
            }
            .foregroundColor(JT.mist)
            .padding(10).padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color(red: 24 / 255, green: 12 / 255, blue: 60 / 255).opacity(0.94)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(JT.blue.opacity(0.5)))
        }
    }
}

/// The full player: the cover glowing in its own colors with the music, the lyric being sung, a scrub bar and controls.
struct PhonePlayer: View {
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var player = TVPlayer.shared
    @ObservedObject private var clock = TVPlayer.shared.clock
    @ObservedObject private var link = DeviceLink.shared // a TV appearing shows its Play on TV button
    @State private var lines: [Engine.LrcLine] = []
    @State private var scrub: Double?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let p = player.palette
        VStack(spacing: 22) {
            Button { dismiss() } label: { Image(systemName: "chevron.down").font(.title2.bold()).foregroundColor(JT.muted).frame(width: 60, height: 40) }
                .padding(.top, 8).accessibilityLabel("Close the player")
            Spacer(minLength: 0)
            if let i = player.current {
                // the glow breathes with the loudness; the frame clock stops when the music does
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !player.playing)) { ctx in
                    let m = LevelMeter.shared.read(at: ctx.date)
                    Artwork(song: i, side: 300, radius: 28)
                        .shadow(color: p.a.opacity(0.4 + Double(m.level) * 0.5), radius: 20 + CGFloat(m.bass) * 40)
                        .shadow(color: p.b.opacity(0.3), radius: 60)
                        .scaleEffect(1 + CGFloat(m.bass) * 0.04)
                }
                .frame(height: 330)
                VStack(spacing: 4) {
                    Text(store.catalog[i].name).font(JT.marker(30)).foregroundColor(JT.mist).lineLimit(1).minimumScaleFactor(0.6)
                    Text(Engine.eraName(store.catalog[i])).font(JT.body(16)).foregroundColor(JT.muted)
                }
                lyric(p.a).frame(height: 64)
                VStack(spacing: 4) {
                    Slider(value: Binding(get: { scrub ?? clock.time }, set: { scrub = $0 }), in: 0...max(player.length, 1)) { editing in
                        if !editing, let s = scrub { player.seek(to: s); scrub = nil }
                    }
                    .tint(p.a)
                    HStack { Text(clockText(scrub ?? clock.time)); Spacer(); Text(clockText(player.length)) }.font(JT.body(12)).foregroundColor(JT.muted)
                }
                HStack(spacing: 44) {
                    Button { player.previous() } label: { Image(systemName: "backward.fill") }
                    Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 72)) }
                    Button { player.next() } label: { Image(systemName: "forward.fill") }
                }
                .font(.system(size: 30)).foregroundColor(JT.mist)
                ForEach(link.peers.filter { $0.kind == "tv" }, id: \.id) { tv in
                    Button {
                        TVRemote.shared.play(player.queue, at: player.index, position: clock.time, on: tv); dismiss()
                    } label: { Label("Play on \(tv.name)", systemImage: "appletv") }
                    .buttonStyle(.bordered).tint(p.a)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .background(ZStack { SkyBackground(); LinearGradient(colors: [p.c.opacity(0.35), .clear], startPoint: .top, endPoint: .center).ignoresSafeArea() })
        .task(id: player.current) { lines = []; if let i = player.current { lines = await store.details(i).lyrics } }
    }

    @ViewBuilder private func lyric(_ glow: Color) -> some View {
        if let n = lines.lastIndex(where: { $0.at <= clock.time + 0.1 }) {
            Text(lines[n].line.isEmpty ? "♪" : lines[n].line)
                .font(JT.body(22, .heavy)).foregroundColor(.white).shadow(color: glow.opacity(0.6), radius: 10)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                .id(n).transition(.opacity)
                .animation(.easeOut(duration: 0.3), value: n)
        }
    }

    private func clockText(_ s: Double) -> String { let t = Int(max(0, s)); return "\(t / 60):" + String(format: "%02d", t % 60) }
}
