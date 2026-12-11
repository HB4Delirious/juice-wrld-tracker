import WatchConnectivity

/// The phone's side of the Watch app (Watch/WatchApp.swift): it sends what's playing and today's Wordle, and takes
/// the Watch's remote buttons and Wordle guesses. WatchConnectivity needs no App Group, so it works on a free team.
@MainActor final class PhoneWatch: NSObject, WCSessionDelegate {
    static let shared = PhoneWatch()
    private var sent: NSDictionary?

    private override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// What the Watch shows: the latest only, delivered when the Watch app next runs.
    func update() {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        let store = TVStore.shared, player = TVPlayer.shared
        var context: [String: Any] = ["playing": player.playing, "day": Engine.localDay(Date())]
        if let i = player.current { context["song"] = store.catalog[i].name; context["era"] = Engine.eraName(store.catalog[i]) }
        if !store.wordlePool.isEmpty {
            let a = store.wordlePool[(Engine.localDay(Date()) * 7919) % store.wordlePool.count]
            context["wordle"] = a.word
            context["wordleSong"] = store.catalog[a.song].name
            context["wordleSaved"] = UserDefaults.standard.string(forKey: "wordleSaved") ?? ""
        }
        guard sent != context as NSDictionary else { return } // only when what the Watch shows changed
        if (try? s.updateApplicationContext(context)) != nil { sent = context as NSDictionary }
    }

    private func handle(_ message: [String: Any]) {
        switch message["cmd"] as? String {
        case "toggle": Task { await PlayActions.toggle() }
        case "next": TVPlayer.shared.next()
        case "previous": TVPlayer.shared.previous()
        case "shuffle": Task { await PlayActions.shuffle() }
        default: break
        }
        // a Wordle guess on the Watch: the phone's game (and so the TV's look of it) picks it up
        // only today's, and never fewer guesses than the phone already has for the same word (it may arrive late)
        if let saved = message["wordleSaved"] as? String, saved.hasPrefix("d\(Engine.localDay(Date())):") {
            let current = UserDefaults.standard.string(forKey: "wordleSaved") ?? ""
            if !(current.hasPrefix(String(saved.prefix { $0 != "|" })) && current.count > saved.count) { UserDefaults.standard.set(saved, forKey: "wordleSaved") }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let m = message.compactMapValues { $0 as? String } // only strings are sent, and they're Sendable
        Task { @MainActor in self.handle(m) }
    }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let m = userInfo.compactMapValues { $0 as? String }
        Task { @MainActor in self.handle(m) }
    }
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.update() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
