import SwiftUI

/// The Mac app's colors and fonts, sized for a TV across the room.
enum JT {
    static let night = Color(red: 10 / 255, green: 6 / 255, blue: 24 / 255)
    static let raise = Color(red: 58 / 255, green: 30 / 255, blue: 108 / 255).opacity(0.82)
    static let line = Color(red: 190 / 255, green: 150 / 255, blue: 1).opacity(0.2)
    static let mist = Color(red: 1, green: 246 / 255, blue: 251 / 255)
    static let muted = Color(red: 195 / 255, green: 178 / 255, blue: 227 / 255)
    static let lavender = Color(red: 1, green: 106 / 255, blue: 213 / 255)
    static let blue = Color(red: 80 / 255, green: 130 / 255, blue: 1)
    static let purple = Color(red: 140 / 255, green: 40 / 255, blue: 190 / 255)
    static let have = Color(red: 201 / 255, green: 242 / 255, blue: 74 / 255)
    static let new = Color(red: 1, green: 160 / 255, blue: 74 / 255)
    static let missing = Color(red: 1, green: 93 / 255, blue: 108 / 255)

    static func marker(_ size: CGFloat) -> Font { .custom("Permanent Marker", size: size) }
    static func body(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .custom("Figtree", size: size).weight(weight) }

}

/// Night sky behind every screen: the Mac app's gradient, aurora clouds drifting slowly across, and faint stars.
struct SkyBackground: View {
    @State private var drift = false
    var body: some View {
        ZStack {
            LinearGradient(colors: [JT.night, Color(red: 29 / 255, green: 11 / 255, blue: 64 / 255), Color(red: 60 / 255, green: 14 / 255, blue: 70 / 255)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Ellipse().fill(JT.lavender.opacity(0.16)).frame(width: 1300, height: 520).blur(radius: 140)
                .offset(x: drift ? 520 : 260, y: drift ? -380 : -300).rotationEffect(.degrees(drift ? -8 : 6))
            Ellipse().fill(JT.blue.opacity(0.13)).frame(width: 1100, height: 460).blur(radius: 140)
                .offset(x: drift ? -620 : -380, y: drift ? 360 : 420).rotationEffect(.degrees(drift ? 10 : -4))
            Ellipse().fill(JT.purple.opacity(0.18)).frame(width: 900, height: 900).blur(radius: 160)
                .offset(x: drift ? 60 : -140, y: drift ? 80 : -40)
            Stars(count: 260, brightness: 0.6)
        }
        .ignoresSafeArea()
        .onAppear { withAnimation(.easeInOut(duration: 24).repeatForever(autoreverses: true)) { drift = true } }
    }
}

/// Stars scattered over the view, the same ones every time.
struct Stars: View {
    var count = 420
    var brightness = 1.0
    var body: some View {
        Canvas { ctx, size in
            var seed: UInt64 = 999
            func next() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 11) / Double(UInt64(1) << 53) }
            for _ in 0..<count {
                let x = next() * size.width, y = next() * size.height, r = 0.6 + next() * 1.8
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: .color(.white.opacity((0.25 + next() * 0.6) * brightness)))
            }
        }
        .allowsHitTesting(false)
    }
}

extension View {
    /// Frosted glass under a group of things, like the Mac app's panels.
    func glassPanel(_ radius: CGFloat = 32) -> some View {
        padding(36)
            .background(RoundedRectangle(cornerRadius: radius).fill(LinearGradient(colors: [Color.white.opacity(0.1), Color.white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.white.opacity(0.12)))
    }
}

/// Nothing to show yet: a sticker and a line saying why.
struct EmptyState: View {
    let image: String
    let text: String
    @State private var bob = false // the sticker floats
    var body: some View {
        VStack(spacing: 28) {
            Image(image).resizable().scaledToFit().frame(height: 170).shadow(color: JT.lavender.opacity(0.5), radius: 30)
                .offset(y: bob ? -14 : 8).rotationEffect(.degrees(bob ? 4 : -4))
                .onAppear { withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { bob = true } }
            Text(text).font(JT.body(30, .medium)).foregroundColor(JT.muted).multilineTextAlignment(.center).frame(maxWidth: 900)
        }
        .frame(maxWidth: .infinity).padding(.top, 60)
    }
}

/// A choice shown as a card with a sticker; the picked one is ringed in lavender.
struct ChoiceCard: View {
    let image: String
    let title: String
    var detail = ""
    let picked: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 12) {
                Image(image).resizable().scaledToFit().frame(height: 80)
                Text(title).font(JT.body(26, .bold)).lineLimit(1)
                if !detail.isEmpty { Text(detail).font(JT.body(18)).foregroundColor(.secondary).lineLimit(2).multilineTextAlignment(.center) }
            }
            .padding(24).frame(maxWidth: .infinity, minHeight: detail.isEmpty ? 170 : 220)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(picked ? JT.lavender : .clear, lineWidth: 5))
        }
        .cardButton()
    }
}

/// A screen's title in marker lettering, as on the Mac.
struct ScreenTitle: View {
    let text: String
    var body: some View {
        Text(text).font(JT.marker(64))
            .foregroundStyle(LinearGradient(colors: [JT.mist, Color(red: 1, green: 190 / 255, blue: 236 / 255), JT.lavender], startPoint: .leading, endPoint: .trailing))
            .shadow(color: JT.lavender.opacity(0.55), radius: 18)
            .shadow(color: .black.opacity(0.5), radius: 2, y: 3)
    }
}

/// A card that grows and glows when the remote is on it.
struct FocusCard<Content: View>: View {
    let action: () -> Void
    @ViewBuilder let content: Content
    var body: some View {
        Button(action: action) { content }.cardButton()
    }
}

func monthLabel(_ m: Int) -> String {
    ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][m % 12] + " \(m / 12)"
}

/// Three colors from the cover, as the Mac player takes them: pixels binned by hue, weighted by how colorful and bright.
struct CoverPalette: Equatable {
    var a: Color, b: Color, c: Color
    static let fallback = CoverPalette(a: JT.lavender, b: Color(red: 0.31, green: 0.51, blue: 1), c: Color(red: 0.55, green: 0.16, blue: 0.75))
    init(a: Color, b: Color, c: Color) { self.a = a; self.b = b; self.c = c }
    init(image: UIImage) {
        let colors = Self.hues(image), f = Self.fallback
        self.init(a: colors.first ?? f.a, b: colors.count > 1 ? colors[1] : colors.first ?? f.b, c: colors.count > 2 ? colors[2] : f.c)
    }
    static func hues(_ image: UIImage) -> [Color] {
        let n = 24
        guard let cg = image.cgImage else { return [] }
        var px = [UInt8](repeating: 0, count: n * n * 4)
        let drawn = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { return [] }
        var bins = [(w: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 12)
        for k in stride(from: 0, to: px.count, by: 4) {
            let r = Double(px[k]) / 255, g = Double(px[k + 1]) / 255, b = Double(px[k + 2]) / 255
            let mx = max(r, g, b), mn = min(r, g, b), s = mx == 0 ? 0 : (mx - mn) / mx
            guard mx > 0.15, s > 0.25 else { continue }
            let d = mx - mn
            var hue = mx == r ? (g - b) / d : mx == g ? 2 + (b - r) / d : 4 + (r - g) / d
            hue = (hue / 6).truncatingRemainder(dividingBy: 1); if hue < 0 { hue += 1 }
            let bin = min(11, Int(hue * 12)), wt = s * mx
            bins[bin].w += wt; bins[bin].r += r * wt; bins[bin].g += g * wt; bins[bin].b += b * wt
        }
        return bins.filter { $0.w > 0.5 }.sorted { $0.w > $1.w }.prefix(3).map { bin in
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0
            UIColor(red: bin.r / bin.w, green: bin.g / bin.w, blue: bin.b / bin.w, alpha: 1).getHue(&h, saturation: &s, brightness: &v, alpha: nil)
            return Color(hue: h, saturation: max(s, 0.55), brightness: max(v, 0.9))
        }
    }
}

/// A round glass button that lights up in the song's color when the remote is on it.
struct RoundButtonStyle: ButtonStyle {
    var tint: Color = .white
    var size: CGFloat = 64
    var filled: [Color]? = nil
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, style: self) }
    private struct Label: View {
        let configuration: ButtonStyleConfiguration
        let style: RoundButtonStyle
        @Environment(\.isFocused) private var focused
        var body: some View {
            configuration.label
                .font(.system(size: style.size * 0.38, weight: .bold)).foregroundColor(.white)
                .frame(width: style.size, height: style.size)
                .background(Circle().fill(style.filled.map { AnyShapeStyle(LinearGradient(colors: $0, startPoint: .topLeading, endPoint: .bottomTrailing)) }
                                          ?? AnyShapeStyle(Color.white.opacity(focused ? 0.28 : 0.1))))
                .overlay(Circle().stroke(focused ? style.tint : Color.white.opacity(0.2), lineWidth: focused ? 3 : 1))
                .shadow(color: style.tint.opacity(focused ? 0.8 : 0), radius: 16)
                .scaleEffect(configuration.isPressed ? 0.92 : focused ? 1.15 : 1)
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

/// Three bars bouncing to the music beside the song that's playing (still when it's paused).
struct NowPlayingBars: View {
    let song: Int
    var color: Color = JT.lavender
    @ObservedObject private var player = TVPlayer.shared
    var body: some View {
        if player.current == song {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !player.playing)) { ctx in
                let m = LevelMeter.shared.peek, t = ctx.date.timeIntervalSinceReferenceDate
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(0..<3) { k in
                        let wobble = 0.5 + 0.5 * sin(t * (7 + Double(k) * 3.1) + Double(k))
                        Capsule().fill(color).frame(width: 7, height: 8 + 26 * CGFloat(player.playing ? max(0.15, Double(m) * wobble) : 0.15))
                    }
                }
                .frame(height: 34, alignment: .bottom)
                .shadow(color: color.opacity(0.8), radius: 6)
            }
        }
    }
}

extension View {
    /// The TV's lifting card style; a plain button elsewhere (the iPhone app shares this file).
    @ViewBuilder func cardButton() -> some View {
        #if os(tvOS)
        buttonStyle(.card)
        #else
        buttonStyle(.plain)
        #endif
    }
}
