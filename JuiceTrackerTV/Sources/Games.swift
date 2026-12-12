import SwiftUI

// The games, with the Mac app's rules (Engine.swift): Trivia, Heardle and Wordle (daily ones turn over at local
// midnight), and a Tier list. Everything is picked with the remote; Wordle has its own letter keys.

private let tileGreen = Color(red: 0.36, green: 0.72, blue: 0.36), tileYellow = Color(red: 0.86, green: 0.70, blue: 0.20), tileGrey = Color.white.opacity(0.14)

/// "d<day>:<answer>|a,b,c" → today's guesses. Keyed by the answer too: new songs in the catalog or library can move
/// today's answer, and old guesses must never be scored against another title (a different length crashed Wordle).
private func savedToday(_ saved: String, answer: String) -> [String] {
    let parts = saved.split(separator: "|", omittingEmptySubsequences: false)
    guard parts.count == 2, parts[0] == "d\(Engine.localDay(Date())):\(answer)" else { return [] }
    return parts[1].split(separator: ",").map(String.init)
}
private func saveToday(_ list: [String], answer: String) -> String { "d\(Engine.localDay(Date())):\(answer)|" + list.joined(separator: ",") }

// MARK: - Trivia

struct TriviaScreen: View {
    @EnvironmentObject private var store: TVStore
    @AppStorage("triviaType") private var type = "mixed"
    @AppStorage("triviaPool") private var pool = "all"
    @State private var round: [Engine.TriviaQuestion] = []
    @State private var n = 0
    @State private var score = 0
    @State private var picked: String?

    private let typeSticker = ["mixed": "jt-sparkles", "era": "jt-era-globe", "producer": "jt-era-vinyl", "year": "jt-era-race", "release": "jt-check", "listen": "jt-era-mic"]
    private let types = [("mixed", "Mixed"), ("era", "Eras"), ("producer", "Producers"), ("year", "Years"), ("release", "Released?"), ("listen", "Name that song")]

    var body: some View {
        Screen(title: "Trivia") {
            if round.isEmpty {
                setup
            } else if n >= round.count {
                VStack(alignment: .leading, spacing: 26) {
                    Text("\(score) of \(round.count)").font(JT.marker(90)).foregroundColor(JT.lavender)
                    Text(score == round.count ? "A perfect round." : score >= round.count / 2 ? "Nice." : "The vault is deep.").font(JT.body(32)).foregroundColor(JT.muted)
                    HStack(spacing: 30) { Button("Play again") { start() }; Button("Change the questions") { round = [] } }
                }
            } else {
                question(round[n])
            }
        }
        .onDisappear { TVPlayer.shared.stopClip() }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 34) {
            Text("Ten questions about the songs. Pick what they're about.").font(JT.body(28)).foregroundColor(JT.muted)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 36), count: 6), spacing: 36) {
                ForEach(types, id: \.0) { t in ChoiceCard(image: typeSticker[t.0] ?? "jt-sparkles", title: t.1, picked: type == t.0) { type = t.0 } }
            }
            HStack(alignment: .center, spacing: 36) {
                ChoiceCard(image: "jt-planet", title: "Every song", picked: pool == "all") { pool = "all" }.frame(width: 300)
                ChoiceCard(image: "jt-heart", title: "Songs I have", picked: pool == "library") { pool = "library" }.frame(width: 300)
                Spacer()
                Button { start() } label: { Label("Start", systemImage: "play.fill").font(JT.body(36, .bold)).padding(.horizontal, 40).padding(.vertical, 10) }
                    .buttonStyle(.borderedProminent).tint(JT.lavender)
            }
            if type == "listen" && store.trackFor.count < 4 { Text("Name that song needs at least 4 of your songs on Plex.").font(JT.body(24)).foregroundColor(JT.missing) }
        }
    }

    private func start() {
        round = Engine.triviaRound(catalog: store.catalog, owned: Array(store.owned), type: type, pool: pool,
                                   clip: { store.trackFor[$0] != nil ? "plex" : nil })
        n = 0; score = 0; picked = nil
        playClip()
    }
    private func playClip() {
        guard n < round.count, !round[n].clip.isEmpty else { return }
        let length = store.trackFor[round[n].song]?.seconds ?? 120
        TVPlayer.shared.clip(round[n].song, from: length * 0.3, seconds: 10)
    }

    private func question(_ q: Engine.TriviaQuestion) -> some View {
        VStack(alignment: .leading, spacing: 30) {
            Text("Question \(n + 1) of \(round.count) · score \(score)").font(JT.body(24)).foregroundColor(JT.muted)
            Text(q.prompt).font(JT.body(44, .bold)).foregroundColor(JT.mist)
            if !q.clip.isEmpty { Button { playClip() } label: { Label("Play the clip again", systemImage: "speaker.wave.2") } }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 30), GridItem(.flexible(), spacing: 30)], spacing: 30) {
                ForEach(q.options, id: \.self) { o in
                    Button {
                        guard picked == nil else { return }
                        picked = o
                        if o == q.answer { score += 1 }
                    } label: {
                        Text(o).font(JT.body(30, .semibold)).frame(maxWidth: .infinity, minHeight: 70)
                    }
                    .tint(picked == nil ? nil : o == q.answer ? JT.have : o == picked ? JT.missing : nil)
                }
            }
            if picked != nil {
                Reveal(song: q.song, side: 150)
                Button(n + 1 < round.count ? "Next question" : "See the score") { n += 1; picked = nil; TVPlayer.shared.stopClip(); playClip() }
            }
        }
    }
}

// MARK: - Heardle

struct HeardleScreen: View {
    @EnvironmentObject private var store: TVStore
    @AppStorage("heardleSaved") private var saved = ""   // "d<day>|id,id,-" (- is a skip)
    @State private var query = ""
    static let steps: [Double] = [1, 2, 4, 7, 11, 16]

    var body: some View {
        let pool = store.heardlePool
        Screen(title: "Heardle") {
            if pool.isEmpty {
                EmptyState(image: "jt-era-mic", text: "Heardle plays clips of your own songs. Sign in to Plex in Settings.")
            } else {
                game(pool[(Engine.localDay(Date()) * 7919) % pool.count]).glassPanel().frame(maxWidth: 1500, alignment: .leading)
            }
        }
        .onDisappear { TVPlayer.shared.stopClip() }
    }

    private func name(_ id: String) -> String? { store.catalog.first { $0.id == id }?.name }

    @ViewBuilder private func game(_ answer: Int) -> some View {
        let round = store.catalog[answer].id, list = savedToday(saved, answer: round), target = Engine.normalize(store.catalog[answer].name)
        let won = list.last.flatMap(name).map { Engine.normalize($0) == target } ?? false
        let done = won || list.count >= 6
        let seconds = done ? 16 : Self.steps[min(list.count, 5)]
        VStack(alignment: .leading, spacing: 24) {
            Text("Name today's song from a clip of your own music. Each wrong guess or skip plays more. Six tries.").font(JT.body(26)).foregroundColor(JT.muted)
            HStack(spacing: 8) {
                ForEach(0..<6, id: \.self) { k in
                    Capsule().fill(k <= min(list.count, 5) || done ? JT.lavender : Color.white.opacity(0.15)).frame(width: CGFloat(Self.steps[k] * 14 + 16), height: 10)
                }
            }
            Button { TVPlayer.shared.clip(answer, from: 0, seconds: seconds) } label: { Label("Play \(Int(seconds)) second\(seconds == 1 ? "" : "s")", systemImage: "play.fill") }
            ForEach(Array(list.enumerated()), id: \.offset) { _, g in
                Text(g == "-" ? "Skipped" : name(g) ?? "?").font(JT.body(26)).foregroundColor(g == list.last && won ? JT.have : JT.missing)
            }
            if done {
                Text(won ? "Got it with \(Int(Self.steps[list.count - 1])) second\(list.count == 1 ? "" : "s")!" : "Out of tries. It was:").font(JT.body(30, .bold))
                Reveal(song: answer)
                Text("A new song tomorrow.").font(JT.body(24)).foregroundColor(JT.muted)
            } else {
                HStack(spacing: 30) {
                    TextField("Search a title", text: $query).frame(width: 700)
                    Button("Skip (+\(Int(Self.steps[min(list.count + 1, 5)] - Self.steps[min(list.count, 5)]))s)") { saved = saveToday(list + ["-"], answer: round) }
                }
                let key = Engine.normalize(query)
                if !key.isEmpty {
                    let hits = store.heardlePool.filter { Engine.normalize(store.catalog[$0].name).contains(key) }.prefix(6)
                    HStack(spacing: 20) {
                        ForEach(Array(hits), id: \.self) { i in
                            Button(store.catalog[i].name) { saved = saveToday(list + [store.catalog[i].id], answer: round); query = "" }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Wordle

struct WordleScreen: View {
    @EnvironmentObject private var store: TVStore
    @AppStorage("wordleSaved") private var saved = ""   // "d<day>|GUESS,GUESS"
    @State private var typed = ""
    @State private var note = ""

    var body: some View {
        let pool = store.wordlePool
        Screen(title: "Wordle") {
            if pool.isEmpty { EmptyState(image: "jt-sparkles", text: "The catalog is still loading.") }
            else { let a = pool[(Engine.localDay(Date()) * 7919) % pool.count]; game(a.word, song: a.song) }
        }
    }

    @ViewBuilder private func game(_ answer: String, song: Int) -> some View {
        let letters = answer.filter { $0 != " " }, list = savedToday(saved, answer: answer)
        let won = list.last == letters, done = won || list.count >= 6
        HStack(alignment: .top, spacing: 40) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(0..<6, id: \.self) { r in row(answer, r < list.count ? list[r] : (r == list.count && !done ? typed : ""), scored: r < list.count) }
            }
            VStack(alignment: .leading, spacing: 20) {
                if done {
                    Text(won ? "Got it in \(list.count)!" : "Out of tries. It was:").font(JT.body(32, .bold))
                    Reveal(song: song)
                    Text("A new title tomorrow.").font(JT.body(24)).foregroundColor(JT.muted)
                } else {
                    Text("Guess today's song title, \(letters.count) letters. Green is the right spot, yellow is elsewhere in the title.")
                        .font(JT.body(24)).foregroundColor(JT.muted)
                    keyboard(answer, list, length: letters.count)
                    if !note.isEmpty { Text(note).font(JT.body(24)).foregroundColor(JT.missing) }
                }
            }
        }
    }

    private func row(_ answer: String, _ text: String, scored: Bool) -> some View {
        let score = scored ? Engine.wordleScore(text, answer) : [], chars = Array(text)
        var next = 0
        let cells: [Int] = answer.map { c in if c == " " { return -1 }; defer { next += 1 }; return next }
        return HStack(spacing: 6) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, n in
                if n < 0 { Color.clear.frame(width: 18, height: 54) } else {
                    let letter = n < chars.count ? String(chars[n]) : ""
                    Text(letter).font(JT.body(28, .heavy)).foregroundColor(.white).frame(width: 54, height: 54)
                        .background(RoundedRectangle(cornerRadius: 10).fill(n < score.count ? [tileGrey, tileYellow, tileGreen][score[n]] : Color.white.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(scored ? 0 : letter.isEmpty ? 0.15 : 0.5), lineWidth: 2))
                }
            }
        }
    }

    /// Letter keys coloured by the best each has done, plus delete and guess.
    private func keyboard(_ answer: String, _ list: [String], length: Int) -> some View {
        var best: [Character: Int] = [:]
        for g in list { for (c, s) in zip(g, Engine.wordleScore(g, answer)) { best[c] = max(best[c] ?? -1, s) } }
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM", "0123456789"], id: \.self) { keys in
                HStack(spacing: 10) {
                    ForEach(Array(keys), id: \.self) { c in
                        Button { if typed.count < length { typed.append(c) } } label: { Text(String(c)).font(JT.body(26, .bold)).frame(width: 34) }
                            .tint(best[c].map { [Color.black, tileYellow, tileGreen][$0] })
                    }
                }
            }
            HStack(spacing: 20) {
                Button { if !typed.isEmpty { typed.removeLast() } } label: { Label("Delete", systemImage: "delete.left") }
                Button("Guess") {
                    guard typed.count == length else { note = "The title has \(length) letters."; return }
                    note = ""; saved = saveToday(list + [typed], answer: answer); typed = ""
                }
            }
        }
    }
}

// MARK: - Tier list

struct TierListScreen: View {
    @EnvironmentObject private var store: TVStore
    @AppStorage(TVSync.listsKey) private var raw = ""     // [TierList] as JSON, shared with your other devices
    @AppStorage("tierListPick") private var pickId = ""
    @State private var choosing: Int?
    private let tiers = ["S", "A", "B", "C", "D"]
    private let colors: [Color] = [Color(red: 1, green: 0.42, blue: 0.45), Color(red: 1, green: 0.66, blue: 0.36), Color(red: 1, green: 0.86, blue: 0.38),
                                   Color(red: 0.55, green: 0.85, blue: 0.45), Color(red: 0.45, green: 0.65, blue: 1)]

    private var lists: [TierList] {
        let decoded = (try? JSONDecoder().decode([TierList].self, from: Data(raw.utf8))) ?? []
        return decoded.isEmpty ? [TierList()] : decoded
    }
    private var list: TierList { lists.first { $0.id == pickId } ?? lists[0] }
    /// Edits the list shown (or adds `new`) in one read of `lists`: with nothing saved, each read makes a new default list.
    private func save(_ change: (inout TierList) -> Void = { _ in }, new: TierList? = nil) {
        var all = lists
        let n = all.firstIndex { $0.id == pickId } ?? 0
        change(&all[n])
        if let new { all.append(new) }
        raw = (try? String(decoding: JSONEncoder().encode(all), as: UTF8.self)) ?? ""
    }
    private func set(_ song: Int, _ tier: Int?) {
        let id = store.catalog[song].id
        save { l in
            for n in l.rows.indices { l.rows[n].removeAll { $0 == id } }
            if let tier { while l.rows.count <= tier { l.rows.append([]) }; l.rows[tier].append(id) }
        }
    }

    var body: some View {
        let list = self.list, placed = Set(list.rows.joined())
        let mine = store.ownedSorted, byId = Dictionary(store.catalog.indices.map { (store.catalog[$0].id, $0) }, uniquingKeysWith: { a, _ in a })
        Screen(title: "Tier list") {
            HStack(spacing: 24) {
                Menu {
                    ForEach(lists) { l in Button(l.name) { pickId = l.id } }
                } label: { Label(list.name, systemImage: "list.number") }
                Button { let n = TierList(name: "Tier list \(lists.count + 1)"); save(new: n); pickId = n.id } label: { Label("New list", systemImage: "plus") }
                Text("Lists sync with Juice Tracker on your Mac, PC and phone.").font(JT.body(22)).foregroundColor(JT.muted)
            }
            HStack(alignment: .top, spacing: 60) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Your songs: press one to rank it").font(JT.body(26, .semibold)).foregroundColor(JT.muted)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(mine.filter { !placed.contains(store.catalog[$0].id) }, id: \.self) { i in SongRow(song: i) { choosing = i } }
                        }
                        .padding(24)
                    }
                }
                .frame(width: 640)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(Array(tiers.enumerated()), id: \.offset) { n, t in
                            HStack(alignment: .top, spacing: 18) {
                                Text(t).font(JT.marker(54)).foregroundColor(.black).frame(width: 100, height: 100).background(RoundedRectangle(cornerRadius: 14).fill(colors[n]))
                                let row = (n < list.rows.count ? list.rows[n] : []).compactMap { byId[$0] } // songs from other devices you don't have here show too
                                ScrollView(.horizontal) {
                                    LazyHStack(spacing: 14) {
                                        ForEach(row, id: \.self) { i in
                                            Button { choosing = i } label: {
                                                HStack(spacing: 14) { Artwork(song: i, side: 56, radius: 10); Text(store.catalog[i].name).font(JT.body(24, .semibold)).lineLimit(1).frame(maxWidth: 320, alignment: .leading) }
                                            }
                                        }
                                        if row.isEmpty { Text("Nothing here yet").font(JT.body(22)).foregroundColor(.secondary).frame(height: 100) }
                                    }
                                    .padding(.vertical, 10)
                                }
                            }
                        }
                    }
                    .padding(24)
                }
                .glassPanel()
            }
        }
        .confirmationDialog(choosing.map { store.catalog[$0].name } ?? "", isPresented: Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } })) {
            ForEach(Array(tiers.enumerated()), id: \.offset) { n, t in Button("Tier \(t)") { if let i = choosing { set(i, n) }; choosing = nil } }
            if let i = choosing, placed.contains(store.catalog[i].id) { Button("Take it off the list", role: .destructive) { set(i, nil); choosing = nil } }
        }
    }
}

/// The answer shown with its artwork and era.
private struct Reveal: View {
    let song: Int
    var side: CGFloat = 220
    @EnvironmentObject private var store: TVStore
    var body: some View {
        HStack(spacing: 28) {
            Artwork(song: song, side: side).shadow(color: JT.lavender.opacity(0.45), radius: 24)
            VStack(alignment: .leading, spacing: 8) {
                Text(store.catalog[song].name).font(JT.marker(side > 180 ? 50 : 38)).foregroundColor(JT.lavender).lineLimit(2)
                Text(Engine.eraName(store.catalog[song])).font(JT.body(26)).foregroundColor(JT.muted)
            }
        }
    }
}
