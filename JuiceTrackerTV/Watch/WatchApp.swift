import SwiftUI
import WatchConnectivity

// Juice Tracker on Apple Watch: a remote for the music on your iPhone, and today's Wordle (the same puzzle as the
// phone's, kept in step with it). Everything comes from the phone (iOS/PhoneWatch.swift), so it needs no App Group.

@main
struct JuiceTrackerWatchApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                RemoteView()
                WatchWordle()
            }
            .tabViewStyle(.verticalPage)
        }
    }
}

@MainActor final class WatchModel: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchModel()

    @Published var song: String?
    @Published var era: String?
    @Published var playing = false
    @Published var wordle: String?      // today's title, as the phone picked it
    @Published var wordleSong: String?
    @Published var wordleSaved = ""

    private override init() {
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ message: [String: String]) {
        let s = WCSession.default
        // a button press only counts now: queued, it would play or skip hours later when the phone next opens the app
        if s.isReachable { s.sendMessage(message, replyHandler: nil) } else if message["cmd"] == nil { s.transferUserInfo(message) }
    }

    private func apply(_ c: [String: Any]) {
        song = c["song"] as? String; era = c["era"] as? String; playing = c["playing"] as? Bool ?? false
        // the phone's word is today's only if it sent it today (the context stays as the phone last left it)
        let today = c["day"] as? Int == Engine.localDay(Date())
        wordle = today ? c["wordle"] as? String : nil; wordleSong = today ? c["wordleSong"] as? String : nil
        // keep a guess made here that the phone hasn't echoed back yet
        if let saved = c["wordleSaved"] as? String, saved.count >= wordleSaved.count || !saved.hasPrefix(String(wordleSaved.prefix(while: { $0 != "|" }))) {
            wordleSaved = saved
        }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let c = session.receivedApplicationContext as NSDictionary
        Task { @MainActor in self.apply(c as? [String: Any] ?? [:]) }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let c = context as NSDictionary
        Task { @MainActor in self.apply(c as? [String: Any] ?? [:]) }
    }
}

private let lime = Color(red: 201 / 255, green: 242 / 255, blue: 74 / 255)
private let pink = Color(red: 1, green: 106 / 255, blue: 213 / 255)
private let muted = Color(red: 195 / 255, green: 178 / 255, blue: 227 / 255)

struct RemoteView: View {
    @ObservedObject private var model = WatchModel.shared

    var body: some View {
        VStack(spacing: 8) {
            Text(model.song ?? "Nothing playing").font(.system(.headline, design: .rounded)).lineLimit(2).multilineTextAlignment(.center)
            Text(model.era ?? "Juice Tracker on your iPhone").font(.system(.footnote, design: .rounded)).foregroundColor(muted).lineLimit(1)
            HStack(spacing: 6) {
                button("backward.fill", "previous")
                button(model.playing ? "pause.fill" : "play.fill", "toggle")
                button("forward.fill", "next")
            }
            Button { model.send(["cmd": "shuffle"]) } label: { Label("Shuffle", systemImage: "shuffle") }.tint(pink)
        }
        .containerBackground(pink.opacity(0.25).gradient, for: .tabView)
    }

    private func button(_ image: String, _ cmd: String) -> some View {
        Button { model.send(["cmd": cmd]) } label: { Image(systemName: image) }.tint(lime)
    }
}

struct WatchWordle: View {
    @ObservedObject private var model = WatchModel.shared
    @State private var typed = ""
    @State private var note = ""

    var body: some View {
        ScrollView {
            if let answer = model.wordle {
                game(answer)
            } else {
                Text("Open Juice Tracker on your iPhone to get today's Wordle.").font(.footnote).foregroundColor(muted).multilineTextAlignment(.center)
            }
        }
        .navigationTitle("Wordle")
    }

    /// "d<day>:<answer>|GUESS,GUESS", the phone's format (iOS/PhoneGames.swift).
    private func guesses(_ answer: String) -> [String] {
        let parts = model.wordleSaved.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0] == "d\(Engine.localDay(Date())):\(answer)" else { return [] }
        return parts[1].split(separator: ",").map(String.init)
    }

    @ViewBuilder private func game(_ answer: String) -> some View {
        let letters = answer.filter { $0 != " " }, list = guesses(answer)
        let won = list.last == letters, done = won || list.count >= 6
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, g in row(answer, g) }
            if done {
                Text(won ? "Got it in \(list.count)!" : "It was \(model.wordleSong ?? answer)").font(.system(.footnote, design: .rounded).bold()).foregroundColor(won ? lime : pink)
            } else {
                Text("\(letters.count) letters, try \(list.count + 1) of 6").font(.caption2).foregroundColor(muted)
                TextField("Guess the title", text: $typed)
                    .onSubmit {
                        let guess = typed.uppercased().filter { $0.isLetter || $0.isNumber }
                        guard guess.count == letters.count else { note = "It has \(letters.count) letters."; return }
                        note = ""; typed = ""
                        let saved = "d\(Engine.localDay(Date())):\(answer)|" + (list + [guess]).joined(separator: ",")
                        model.wordleSaved = saved
                        model.send(["wordleSaved": saved])
                    }
                if !note.isEmpty { Text(note).font(.caption2).foregroundColor(pink) }
            }
        }
    }

    private func row(_ answer: String, _ guess: String) -> some View {
        let score = Engine.wordleScore(guess, answer), chars = Array(guess)
        let colors = [Color.white.opacity(0.15), Color(red: 0.86, green: 0.70, blue: 0.20), Color(red: 0.36, green: 0.72, blue: 0.36)]
        return HStack(spacing: 2) {
            ForEach(chars.indices, id: \.self) { n in
                Text(String(chars[n])).font(.system(size: 11, weight: .heavy, design: .rounded))
                    .frame(maxWidth: 16, minHeight: 18)
                    .background(RoundedRectangle(cornerRadius: 3).fill(n < score.count ? colors[score[n]] : colors[0]))
            }
        }
    }
}
