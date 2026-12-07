import SwiftUI

// Party games (docs/link.md party.*): the TV hosts Trivia or Heardle, phones on the network join and buzz in.
// The fastest right answer scores 3, every other right answer 1. Rounds run on a clock, so nobody holds the remote.

@MainActor final class PartyHost: ObservableObject {
    static let shared = PartyHost()

    struct Player: Identifiable { let id: String; var name: String; var score = 0 }
    struct Round { let prompt: String; let choices: [String]; let correct: Int; let song: Int; let clip: Bool }
    enum Phase: Equatable { case off, lobby, asking, result, done }

    @Published private(set) var phase = Phase.off
    @Published private(set) var game = "trivia"
    @Published private(set) var players: [Player] = []
    @Published private(set) var rounds: [Round] = []
    @Published private(set) var n = 0
    @Published private(set) var answers: [String: (choice: Int, ms: Int)] = [:]  // player id → this round's buzz
    @Published private(set) var first: String?
    @Published private(set) var deadline = Date()
    static let seconds = 15.0
    private var asked = Date()
    private var clock: Task<Void, Never>?
    private var listening = false

    private func listen() {
        guard !listening else { return }
        listening = true
        let link = DeviceLink.shared
        link.on("party.join") { [weak self] peer, m in
            guard let self, self.phase != .off else { return }
            let name = (m["name"] as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(24)) } ?? peer.name
            if let k = self.players.firstIndex(where: { $0.id == peer.id }) { self.players[k].name = name } else { self.players.append(Player(id: peer.id, name: name)) }
            self.sendPlayers()
            if self.phase == .asking, let q = self.rounds[safe: self.n] { link.send(self.question(q), to: peer) } // joined mid-round
        }
        link.on("party.buzz") { [weak self] peer, m in
            guard let self, self.phase == .asking, m["round"] as? Int == self.n, self.answers[peer.id] == nil,
                  self.players.contains(where: { $0.id == peer.id }), let choice = m["choice"] as? Int else { return } // late or repeat buzzes don't count
            self.answers[peer.id] = (choice, m["ms"] as? Int ?? Int(Date().timeIntervalSince(self.asked) * 1000))
            if self.answers.count >= self.players.count { self.reveal() }
        }
        link.onConnect { [weak self] peer in
            guard let self, self.phase != .off else { return }
            link.send(["type": "party.open", "game": self.game], to: peer)
        }
    }

    func open(_ game: String) {
        listen()
        clock?.cancel()
        self.game = game; players = []; rounds = []; n = 0; phase = .lobby
        DeviceLink.shared.broadcast(["type": "party.open", "game": game], kinds: ["phone"])
    }

    func start() {
        let store = TVStore.shared
        if game == "heardle" {
            let pool = store.heardlePool
            rounds = pool.shuffled().prefix(10).map { song in
                var titles = Set([store.catalog[song].name])
                var choices = [store.catalog[song].name]
                for other in pool.shuffled() where choices.count < 4 && titles.insert(store.catalog[other].name).inserted { choices.append(store.catalog[other].name) }
                choices.shuffle()
                return Round(prompt: "Name this song", choices: choices, correct: choices.firstIndex(of: store.catalog[song].name) ?? 0, song: song, clip: true)
            }
        } else {
            rounds = Engine.triviaRound(catalog: store.catalog, owned: Array(store.owned), type: "mixed", pool: "all",
                                        clip: { store.trackFor[$0] != nil ? "plex" : nil })
                .map { q in Round(prompt: q.prompt, choices: q.options, correct: q.options.firstIndex(of: q.answer) ?? 0, song: q.song, clip: !q.clip.isEmpty) }
        }
        for k in players.indices { players[k].score = 0 }
        n = 0
        ask()
    }

    private func ask() {
        guard let q = rounds[safe: n] else { finish(); return }
        answers = [:]; first = nil; asked = Date(); deadline = asked.addingTimeInterval(Self.seconds); phase = .asking
        if q.clip { TVPlayer.shared.clip(q.song, from: (TVStore.shared.trackFor[q.song]?.seconds ?? 120) * 0.3, seconds: Self.seconds) }
        DeviceLink.shared.broadcast(question(q), kinds: ["phone"])
        let round = n
        clock?.cancel()
        clock = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.seconds * 1e9))
            guard let self, !Task.isCancelled, self.n == round, self.phase == .asking else { return }
            self.reveal()
        }
    }

    private func question(_ q: Round) -> [String: Any] { ["type": "party.question", "round": n, "prompt": q.prompt, "choices": q.choices] }

    private func reveal() {
        guard phase == .asking, let q = rounds[safe: n] else { return }
        let right = answers.filter { $0.value.choice == q.correct }.sorted { $0.value.ms < $1.value.ms }.map(\.key)
        first = right.first
        for id in right { if let k = players.firstIndex(where: { $0.id == id }) { players[k].score += id == first ? 3 : 1 } }
        phase = .result
        TVPlayer.shared.stopClip()
        DeviceLink.shared.broadcast(["type": "party.result", "round": n, "correct": q.correct, "first": first ?? NSNull(), "players": playerList()], kinds: ["phone"])
        let round = n
        clock = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000) // time to see who got it, then the next round
            guard let self, !Task.isCancelled, self.n == round, self.phase == .result else { return }
            self.n += 1; self.ask()
        }
    }

    private func finish() { phase = .done; sendPlayers() }

    func close() {
        clock?.cancel(); TVPlayer.shared.stopClip()
        if phase != .off { DeviceLink.shared.broadcast(["type": "party.close"], kinds: ["phone"]) }
        phase = .off; players = []
    }

    private func playerList() -> [[String: Any]] { players.map { ["id": $0.id, "name": $0.name, "score": $0.score] } }
    private func sendPlayers() { DeviceLink.shared.broadcast(["type": "party.players", "players": playerList()], kinds: ["phone"]) }
}

extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

// MARK: - The TV screen

struct PartyScreen: View {
    @EnvironmentObject private var store: TVStore
    @ObservedObject private var host = PartyHost.shared
    private let colors: [Color] = [Color(red: 1, green: 0.42, blue: 0.45), Color(red: 0.45, green: 0.65, blue: 1), Color(red: 1, green: 0.8, blue: 0.3), Color(red: 0.5, green: 0.85, blue: 0.45)]

    var body: some View {
        Screen(title: host.game == "heardle" && host.phase != .off ? "Party Heardle" : host.phase == .off ? "Party" : "Party Trivia") {
            switch host.phase {
            case .off: setup
            case .lobby: lobby
            case .asking, .result: round
            case .done: final
            }
        }
        .onDisappear { host.close() }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 30) {
            Text("Everyone plays on their phone: open Juice Tracker on an iPhone on this network, then Games and Party.").font(JT.body(28)).foregroundColor(JT.muted)
            HStack(spacing: 40) {
                ChoiceCard(image: "jt-flash", title: "Party Trivia", detail: "Ten questions about the songs", picked: false) { host.open("trivia") }.frame(width: 420)
                ChoiceCard(image: "jt-era-mic", title: "Party Heardle", detail: "Name the song from a clip", picked: false) { host.open("heardle") }.frame(width: 420)
            }
            if store.heardlePool.count < 4 { Text("Party Heardle needs at least 4 of your songs on Plex.").font(JT.body(24)).foregroundColor(JT.missing) }
        }
    }

    private var lobby: some View {
        VStack(alignment: .leading, spacing: 30) {
            Text("On your phones: Juice Tracker › Games › Party, then Join.").font(JT.body(34, .semibold)).foregroundColor(JT.mist)
            scoreboard
            if host.players.isEmpty { Text("Waiting for players…").font(JT.body(28)).foregroundColor(JT.muted) }
            HStack(spacing: 30) {
                Button { host.start() } label: { Label("Start", systemImage: "play.fill").font(JT.body(32, .bold)).padding(.horizontal, 30) }
                    .disabled(host.players.isEmpty || (host.game == "heardle" && store.heardlePool.count < 4))
                Button("Cancel") { host.close() }
            }
        }
    }

    @ViewBuilder private var round: some View {
        if let q = host.rounds[safe: host.n] {
            VStack(alignment: .leading, spacing: 30) {
                HStack {
                    Text("Round \(host.n + 1) of \(host.rounds.count)").font(JT.body(26)).foregroundColor(JT.muted)
                    Spacer()
                    if host.phase == .asking {
                        Text("\(host.answers.count) of \(host.players.count) answered").font(JT.body(26)).foregroundColor(JT.muted)
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text("\(max(0, Int(host.deadline.timeIntervalSince(ctx.date).rounded(.up))))").font(JT.marker(56)).foregroundColor(JT.lavender).frame(width: 90)
                        }
                    }
                }
                Text(q.prompt).font(JT.body(50, .bold)).foregroundColor(JT.mist)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 30), GridItem(.flexible(), spacing: 30)], spacing: 30) {
                    ForEach(Array(q.choices.enumerated()), id: \.offset) { k, c in
                        let shown = host.phase == .result
                        Text(c).font(JT.body(34, .bold)).foregroundColor(.white).lineLimit(2).frame(maxWidth: .infinity, minHeight: 110)
                            .background(RoundedRectangle(cornerRadius: 22).fill(colors[k % 4].opacity(shown && k != q.correct ? 0.2 : 0.85)))
                            .overlay(RoundedRectangle(cornerRadius: 22).stroke(shown && k == q.correct ? Color.white : .clear, lineWidth: 5))
                    }
                }
                if host.phase == .result {
                    HStack(spacing: 40) {
                        Text(host.first.flatMap { id in host.players.first { $0.id == id }?.name }.map { "\($0) got it first! +3" } ?? "Nobody got that one.")
                            .font(JT.marker(44)).foregroundColor(JT.have)
                        Spacer()
                        scoreboard
                    }
                }
            }
        }
    }

    private var final: some View {
        VStack(alignment: .leading, spacing: 30) {
            if let winner = host.players.max(by: { $0.score < $1.score }) {
                Text("\(winner.name) wins!").font(JT.marker(80)).foregroundColor(JT.lavender).shadow(color: JT.lavender.opacity(0.6), radius: 20)
            }
            scoreboard
            HStack(spacing: 30) { Button("Play again") { host.start() }; Button("Done") { host.close() } }
        }
    }

    private var scoreboard: some View {
        HStack(spacing: 24) {
            ForEach(host.players.sorted { $0.score > $1.score }) { p in
                VStack(spacing: 6) {
                    Text(p.name).font(JT.body(26, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                    Text("\(p.score)").font(JT.marker(44)).foregroundColor(JT.lavender)
                    if host.phase == .asking { Image(systemName: host.answers[p.id] == nil ? "ellipsis" : "checkmark.circle.fill").foregroundColor(host.answers[p.id] == nil ? JT.muted : JT.have) }
                }
                .frame(minWidth: 180).glassPanel(20)
            }
        }
    }
}
