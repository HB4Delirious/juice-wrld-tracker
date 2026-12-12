import SwiftUI

/// Your phone as a buzzer for the Apple TV's party games (docs/link.md party.*): join, then tap an answer fast.
@MainActor final class PartyGuest: ObservableObject {
    static let shared = PartyGuest()

    struct Question: Equatable { let round: Int; let prompt: String; let choices: [String]; let at: Date }
    struct Score: Identifiable, Equatable { let id: String; let name: String; let score: Int }

    @Published private(set) var tv: DeviceLink.Peer?        // the TV with a game open
    @Published private(set) var game = ""
    @Published private(set) var joined = false
    @Published private(set) var players: [Score] = []
    @Published private(set) var question: Question?
    @Published private(set) var picked: Int?
    @Published private(set) var result: (correct: Int, first: String?)?

    func start() {
        let link = DeviceLink.shared
        link.on("party.open") { [weak self] peer, m in
            guard let self, peer.kind == "tv" else { return }
            let same = self.tv?.id == peer.id
            self.tv = peer; self.game = m["game"] as? String ?? "trivia"
            // the TV announces again after a reconnect or a new game: stay in it (joining twice is harmless)
            if same, self.joined { link.send(["type": "party.join", "name": self.name], to: peer) } else { self.joined = false; self.question = nil; self.result = nil }
        }
        link.on("party.players") { [weak self] peer, m in
            guard peer.id == self?.tv?.id else { return }
            self?.players = Self.scores(m["players"])
        }
        link.on("party.question") { [weak self] peer, m in
            guard let self, peer.id == self.tv?.id, self.joined else { return }
            self.question = Question(round: m["round"] as? Int ?? 0, prompt: m["prompt"] as? String ?? "", choices: m["choices"] as? [String] ?? [], at: Date())
            self.picked = nil; self.result = nil
        }
        link.on("party.result") { [weak self] peer, m in
            guard let self, peer.id == self.tv?.id, m["round"] as? Int == self.question?.round else { return }
            self.result = (m["correct"] as? Int ?? -1, m["first"] as? String)
            self.players = Self.scores(m["players"])
        }
        link.on("party.close") { [weak self] peer, _ in
            guard peer.id == self?.tv?.id else { return }
            self?.tv = nil; self?.joined = false; self?.question = nil; self?.result = nil; self?.players = []
        }
    }

    var me: String { DeviceLink.shared.id }
    private var name = ""

    func join(as name: String) {
        guard let tv else { return }
        self.name = name
        DeviceLink.shared.send(["type": "party.join", "name": name], to: tv)
        joined = true
    }

    func buzz(_ choice: Int) {
        guard let tv, let q = question, picked == nil, result == nil else { return }
        picked = choice
        DeviceLink.shared.send(["type": "party.buzz", "round": q.round, "choice": choice, "ms": Int(Date().timeIntervalSince(q.at) * 1000)], to: tv)
    }

    private static func scores(_ raw: Any?) -> [Score] {
        (raw as? [[String: Any]] ?? []).map { Score(id: $0["id"] as? String ?? "", name: $0["name"] as? String ?? "", score: $0["score"] as? Int ?? 0) }
    }
}

struct PhonePartyScreen: View {
    @ObservedObject private var party = PartyGuest.shared
    @AppStorage("partyName") private var name = UIDevice.current.name
    private let colors: [Color] = [Color(red: 1, green: 0.42, blue: 0.45), Color(red: 0.45, green: 0.65, blue: 1), Color(red: 1, green: 0.8, blue: 0.3), Color(red: 0.5, green: 0.85, blue: 0.45)]

    var body: some View {
        Page(title: "Party") {
            if party.tv == nil {
                Text("Open Party on your Apple TV and pick a game. It shows up here when it's ready to join.").font(JT.body(17)).foregroundColor(JT.muted)
                ProgressView().tint(JT.lavender)
            } else if !party.joined {
                Text("\(party.tv?.name ?? "Your TV") is starting Party \(party.game == "heardle" ? "Heardle" : "Trivia").").font(JT.body(18, .semibold)).foregroundColor(JT.mist)
                TextField("Your name", text: $name).textFieldStyle(.roundedBorder)
                Button { party.join(as: name) } label: { Text("Join").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).controlSize(.large)
            } else if let q = party.question {
                Text("Round \(q.round + 1)").font(JT.body(14)).foregroundColor(JT.muted)
                Text(q.prompt).font(JT.body(20, .bold)).foregroundColor(JT.mist)
                ForEach(Array(q.choices.enumerated()), id: \.offset) { k, c in
                    let shown = party.result != nil
                    Button { party.buzz(k) } label: {
                        Text(c).font(JT.body(18, .bold)).foregroundColor(.white).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 64)
                            .background(RoundedRectangle(cornerRadius: 16).fill(colors[k % 4].opacity(dim(k) ? 0.25 : 0.9)))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(shown && k == party.result?.correct ? Color.white : party.picked == k ? JT.mist.opacity(0.7) : .clear, lineWidth: 4))
                    }
                    .buttonStyle(.plain).disabled(party.picked != nil || shown)
                }
                if let r = party.result {
                    Text(r.first == party.me ? "First! +3" : party.picked == r.correct ? "Right! +1" : party.picked == nil ? "Too slow" : "Not that one")
                        .font(JT.marker(30)).foregroundColor(party.picked == r.correct ? JT.have : JT.missing)
                } else if party.picked != nil {
                    Text("Locked in").font(JT.marker(26)).foregroundColor(JT.lavender)
                }
                scores
            } else {
                Text("You're in. Watch the TV, the game starts there.").font(JT.body(18, .semibold)).foregroundColor(JT.mist)
                scores
            }
        }
    }

    private func dim(_ k: Int) -> Bool {
        if let r = party.result { return k != r.correct }
        return party.picked != nil && party.picked != k
    }

    private var scores: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(party.players.sorted { $0.score > $1.score }) { p in
                HStack {
                    Text(p.name).font(JT.body(16, p.id == party.me ? .bold : .regular)).foregroundColor(JT.mist)
                    Spacer()
                    Text("\(p.score)").font(JT.marker(20)).foregroundColor(JT.lavender)
                }
            }
        }
        .padding(.top, 8)
    }
}
