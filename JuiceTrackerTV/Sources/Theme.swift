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

/// Night sky behind every screen.
struct SkyBackground: View {
    var body: some View {
        LinearGradient(colors: [JT.night, Color(red: 29 / 255, green: 11 / 255, blue: 64 / 255), Color(red: 60 / 255, green: 14 / 255, blue: 70 / 255)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea()
    }
}

/// A screen's title in marker lettering, as on the Mac.
struct ScreenTitle: View {
    let text: String
    var body: some View { Text(text).font(JT.marker(64)).foregroundColor(JT.mist) }
}

/// A card that grows and glows when the remote is on it.
struct FocusCard<Content: View>: View {
    let action: () -> Void
    @ViewBuilder let content: Content
    var body: some View {
        Button(action: action) { content }.buttonStyle(.card)
    }
}

func monthLabel(_ m: Int) -> String {
    ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][m % 12] + " \(m / 12)"
}
