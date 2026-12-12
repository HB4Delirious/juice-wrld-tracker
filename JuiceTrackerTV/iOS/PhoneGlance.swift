import ActivityKit
import SwiftUI
import WidgetKit

/// Where Siri, a widget tap or a juicetracker:// link sends the app: a tab, and a daily game to open in it.
@MainActor final class PhoneNav: ObservableObject {
    static let shared = PhoneNav()
    @Published var tab = "home"
    @Published var game: String?

    func open(_ game: String) { tab = "games"; self.game = game }

    /// juicetracker://heardle, juicetracker://wordle, juicetracker://player
    func handle(_ url: URL) {
        switch url.host() {
        case "heardle", "wordle": open(url.host()!)
        case "player": if TVPlayer.shared.current != nil { tab = "home" }
        default: break
        }
    }
}

// MARK: - Widgets' feed

@MainActor enum PhoneGlance {
    private static var last: Glance?

    /// Writes what the widgets show and asks them to redraw, when it changed (the app checks every second or so).
    static func update() {
        let store = TVStore.shared, player = TVPlayer.shared
        let song = player.current.map { store.catalog[$0] }
        var g = Glance(song: song?.name, era: song.map(Engine.eraName), playing: player.playing,
                       have: store.trackFor.count, total: store.catalog.count)
        g.heardle = heardle(store); g.wordle = wordle(store)
        if var old = last, Calendar.current.isDateInToday(old.at) { old.at = g.at; if old == g { return } }
        last = g
        g.write()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static let today = { Engine.localDay(Date()) * 7919 }

    private static func heardle(_ store: TVStore) -> String? {
        guard !store.heardlePool.isEmpty else { return nil }
        let answer = store.heardlePool[today() % store.heardlePool.count], target = Engine.normalize(store.catalog[answer].name)
        let list = savedToday(UserDefaults.standard.string(forKey: "heardleSaved") ?? "", answer: store.catalog[answer].id)
        let won = list.last.flatMap { id in store.catalog.first { $0.id == id } }.map { Engine.normalize($0.name) == target } ?? false
        return status(list.count, won: won)
    }

    private static func wordle(_ store: TVStore) -> String? {
        guard !store.wordlePool.isEmpty else { return nil }
        let answer = store.wordlePool[today() % store.wordlePool.count].word
        let list = savedToday(UserDefaults.standard.string(forKey: "wordleSaved") ?? "", answer: answer)
        return status(list.count, won: list.last == answer.filter { $0 != " " })
    }

    private static func status(_ tries: Int, won: Bool) -> String {
        won ? "Got it in \(tries)" : tries >= 6 ? "Missed it" : tries == 0 ? "Not played yet" : "\(tries) of 6 tries"
    }
}

// MARK: - Party Live Activity

/// The Lock Screen and Dynamic Island card while this phone is in an Apple TV party game. It updates while the app
/// runs (it does in the background while music plays); without a server to push updates it can lag when suspended.
@MainActor enum PartyLive {
    private static var activity: Activity<PartyActivity>?

    static func sync(_ party: PartyGuest) {
        guard party.joined, let tv = party.tv else { end(); return }
        let ranked = party.players.sorted { $0.score > $1.score }
        let mine = ranked.firstIndex { $0.id == party.me }
        var line = "Waiting for the next question"
        if let q = party.question {
            if let r = party.result {
                let answer = q.choices.indices.contains(r.correct) ? q.choices[r.correct] : "?"
                line = (party.picked == r.correct ? "Right! " : "It was ") + answer + (r.first == party.me ? " (you were first)" : "")
            } else { line = q.prompt }
        }
        let state = PartyActivity.ContentState(round: party.question?.round ?? 0, line: line, score: mine.map { ranked[$0].score } ?? 0,
                                               rank: mine.map { $0 + 1 } ?? 0, players: ranked.count)
        if let activity {
            Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            activity = try? Activity.request(attributes: PartyActivity(tv: tv.name, game: party.game.capitalized),
                                             content: ActivityContent(state: state, staleDate: nil))
        }
    }

    static func end() {
        guard let a = activity else { return }
        activity = nil
        Task { await a.end(nil, dismissalPolicy: .immediate) }
    }
}
