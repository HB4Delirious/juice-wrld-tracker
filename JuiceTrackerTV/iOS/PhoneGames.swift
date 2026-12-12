import SwiftUI

// The TV's games on the phone, with the same rules (Engine.swift) and the same saved keys, so each device keeps its own
// daily rounds. Tier lists are shared with your other devices (Sync.swift).

private let tileGreen = Color(red: 0.36, green: 0.72, blue: 0.36), tileYellow = Color(red: 0.86, green: 0.70, blue: 0.20), tileGrey = Color.white.opacity(0.14)

/// "d<day>:<answer>|a,b,c" → today's guesses (keyed by the answer, as on the TV).
func savedToday(_ saved: String, answer: String) -> [String] {
    let parts = saved.split(separator: "|", omittingEmptySubsequences: false)
    guard parts.count == 2, parts[0] == "d\(Engine.localDay(Date())):\(answer)" else { return [] }
    return parts[1].split(separator: ",").map(String.init)
}
func saveToday(_ list: [String], answer: String) -> String { "d\(Engine.localDay(Date())):\(answer)|" + list.joined(separator: ",") }

struct GamesScreen: View {
    @ObservedObject private var nav = PhoneNav.shared

    var body: some View {
        Page(title: "Games") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 14)], spacing: 14) {
                game("Party on TV", "jt-sticker6", "Play on your Apple TV with phones as buzzers.", wide: true) { PhonePartyScreen() }
                game("Trivia", "jt-era-vinyl", "Ten questions about the songs.") { PhoneTrivia() }
                game("Heardle", "jt-era-mic", "Name today's song from a clip.") { PhoneHeardle() }
                game("Wordle", "jt-era-globe", "Guess today's song title.") { PhoneWordle() }
                game("Tier list", "jt-era-999", "Rank your songs, synced with your other devices.") { PhoneTierList() }
            }
        }
        // Siri, a widget or a link opening today's game
        .navigationDestination(item: $nav.game) { $0 == "wordle" ? AnyView(PhoneWordle()) : AnyView(PhoneHeardle()) }
    }
    private func game<D: View>(_ title: String, _ image: String, _ detail: String, wide: Bool = false, @ViewBuilder _ dest: @escaping () -> D) -> some View {
        NavigationLink { dest() } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(image).resizable().scaledToFit().frame(height: 64).shadow(color: JT.lavender.opacity(0.45), radius: 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(title).font(JT.marker(22)).foregroundColor(JT.mist)
                Text(detail).font(JT.body(14)).foregroundColor(JT.muted).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(16).frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
            .background(wide ? RoundedRectangle(cornerRadius: 20).fill(LinearGradient(colors: [JT.purple.opacity(0.7), JT.lavender.opacity(0.45)], startPoint: .topLeading, endPoint: .bottomTrailing)) : nil)
            .card()
        }
        .buttonStyle(.plain)
    }
}

/// The answer with its artwork and era.
private struct Reveal: View {
    let song: Int
    @EnvironmentObject private var store: TVStore
    var body: some View {
        HStack(spacing: 14) {
            Artwork(song: song, side: 90).shadow(color: JT.lavender.opacity(0.45), radius: 14)
            VStack(alignment: .leading, spacing: 4) {
                Text(store.catalog[song].name).font(JT.marker(24)).foregroundColor(JT.lavender).lineLimit(2)
                Text(Engine.eraName(store.catalog[song])).font(JT.body(14)).foregroundColor(JT.muted)
            }
        }
    }
}

// MARK: - Trivia

struct PhoneTrivia: View {
    @EnvironmentObject private var store: TVStore
    @AppStorage("triviaType") private var type = "mixed"
    @AppStorage("triviaPool") private var pool = "all"
    @State private var round: [Engine.TriviaQuestion] = []
    @State private var n = 0
    @State private var score = 0
    @State private var picked: String?
    private let types = [("mixed", "Mixed"), ("era", "Eras"), ("producer", "Producers"), ("year", "Years"), ("release", "Released?"), ("listen", "Name that song")]

    var body: some View {
        Page(title: "Trivia") {
            if round.isEmpty {
                Picker("Questions about", selection: $type) { ForEach(types, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.menu)
                Picker("Songs", selection: $pool) { Text("Every song").tag("all"); Text("Songs I have").tag("library") }.pickerStyle(.segmented)
                if type == "listen" && store.trackFor.count < 4 { Text("Name that song needs at least 4 of your songs on Plex.").font(JT.body(14)).foregroundColor(JT.missing) }
                Button { start() } label: { Label("Start", systemImage: "play.fill").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).controlSize(.large)
            } else if n >= round.count {
                Text("\(score) of \(round.count)").font(JT.marker(56)).foregroundColor(JT.lavender)
                Text(score == round.count ? "A perfect round." : score >= round.count / 2 ? "Nice." : "The vault is deep.").font(JT.body(18)).foregroundColor(JT.muted)
                HStack { Button("Play again") { start() }.buttonStyle(.borderedProminent); Button("Change the questions") { round = [] }.buttonStyle(.bordered) }
            } else {
                let q = round[n]
                Text("Question \(n + 1) of \(round.count) · score \(score)").font(JT.body(14)).foregroundColor(JT.muted)
                Text(q.prompt).font(JT.body(22, .bold)).foregroundColor(JT.mist)
                if !q.clip.isEmpty { Button { playClip() } label: { Label("Play the clip again", systemImage: "speaker.wave.2") } }
                ForEach(q.options, id: \.self) { o in
                    Button {
                        guard picked == nil else { return }
                        picked = o
                        if o == q.answer { score += 1 }
                    } label: { Text(o).font(JT.body(17, .semibold)).frame(maxWidth: .infinity, minHeight: 34) }
                    .buttonStyle(.bordered)
                    .tint(picked == nil ? JT.lavender : o == q.answer ? JT.have : o == picked ? JT.missing : .gray)
                }
                if picked != nil {
                    Reveal(song: q.song)
                    Button(n + 1 < round.count ? "Next question" : "See the score") { n += 1; picked = nil; TVPlayer.shared.stopClip(); playClip() }.buttonStyle(.borderedProminent)
                }
            }
        }
        .onDisappear { TVPlayer.shared.stopClip() }
    }

    private func start() {
        round = Engine.triviaRound(catalog: store.catalog, owned: Array(store.owned), type: type, pool: pool, clip: { store.trackFor[$0] != nil ? "plex" : nil })
        n = 0; score = 0; picked = nil
        playClip()
    }
    private func playClip() {
        guard n < round.count, !round[n].clip.isEmpty else { return }
        TVPlayer.shared.clip(round[n].song, from: (store.trackFor[round[n].song]?.seconds ?? 120) * 0.3, seconds: 10)
    }
}

// MARK: - Heardle

struct PhoneHeardle: View {
    @EnvironmentObject private var store: TVStore
    @AppStorage("heardleSaved") private var saved = ""
    @State private var query = ""
    private let steps: [Double] = [1, 2, 4, 7, 11, 16]

    var body: some View {
        let pool = store.heardlePool
        Page(title: "Heardle") {
            if pool.isEmpty {
                Text("Heardle plays clips of your own songs. Sign in to Plex in Settings.").font(JT.body(16)).foregroundColor(JT.muted)
            } else {
                game(pool[(Engine.localDay(Date()) * 7919) % pool.count])
            }
        }
        .onDisappear { TVPlayer.shared.stopClip() }
    }

    private func name(_ id: String) -> String? { store.catalog.first { $0.id == id }?.name }

    @ViewBuilder private func game(_ answer: Int) -> some View {
        let round = store.catalog[answer].id, list = savedToday(saved, answer: round), target = Engine.normalize(store.catalog[answer].name)
        let won = list.last.flatMap(name).map { Engine.normalize($0) == target } ?? false
        let done = won || list.count >= 6
        let seconds = done ? 16 : steps[min(list.count, 5)]
        Text("Each wrong guess or skip plays more. Six tries.").font(JT.body(15)).foregroundColor(JT.muted)
        HStack(spacing: 4) {
            ForEach(0..<6, id: \.self) { k in Capsule().fill(k <= min(list.count, 5) || done ? JT.lavender : Color.white.opacity(0.15)).frame(width: CGFloat(steps[k] * 5 + 8), height: 8) }
        }
        Button { TVPlayer.shared.clip(answer, from: 0, seconds: seconds) } label: { Label("Play \(Int(seconds)) second\(seconds == 1 ? "" : "s")", systemImage: "play.fill") }
            .buttonStyle(.borderedProminent)
        ForEach(Array(list.enumerated()), id: \.offset) { _, g in
            Text(g == "-" ? "Skipped" : name(g) ?? "?").font(JT.body(16)).foregroundColor(g == list.last && won ? JT.have : JT.missing)
        }
        if done {
            Text(won ? "Got it with \(Int(steps[list.count - 1])) second\(list.count == 1 ? "" : "s")!" : "Out of tries. It was:").font(JT.body(18, .bold))
            Reveal(song: answer)
            Text("A new song tomorrow.").font(JT.body(14)).foregroundColor(JT.muted)
        } else {
            HStack {
                TextField("Search a title", text: $query).textFieldStyle(.roundedBorder)
                Button("Skip") { saved = saveToday(list + ["-"], answer: round) }.buttonStyle(.bordered)
            }
            let key = Engine.normalize(query)
            if !key.isEmpty {
                ForEach(Array(store.heardlePool.filter { Engine.normalize(store.catalog[$0].name).contains(key) }.prefix(6)), id: \.self) { i in
                    Button(store.catalog[i].name) { saved = saveToday(list + [store.catalog[i].id], answer: round); query = "" }
                }
            }
        }
    }
}

// MARK: - Wordle

struct PhoneWordle: View {
    @EnvironmentObject private var store: TVStore
    @AppStorage("wordleSaved") private var saved = ""
    @State private var typed = ""
    @State private var note = ""

    var body: some View {
        let pool = store.wordlePool
        Page(title: "Wordle") {
            if pool.isEmpty { Text("The catalog is still loading.").foregroundColor(JT.muted) }
            else { let a = pool[(Engine.localDay(Date()) * 7919) % pool.count]; game(a.word, song: a.song) }
        }
    }

    @ViewBuilder private func game(_ answer: String, song: Int) -> some View {
        let letters = answer.filter { $0 != " " }, list = savedToday(saved, answer: answer)
        let won = list.last == letters, done = won || list.count >= 6
        VStack(alignment: .leading, spacing: 5) {
            ForEach(0..<6, id: \.self) { r in row(answer, r < list.count ? list[r] : (r == list.count && !done ? typed : ""), scored: r < list.count) }
        }
        if done {
            Text(won ? "Got it in \(list.count)!" : "Out of tries. It was:").font(JT.body(18, .bold))
            Reveal(song: song)
            Text("A new title tomorrow.").font(JT.body(14)).foregroundColor(JT.muted)
        } else {
            Text("Today's song title, \(letters.count) letters. Green is the right spot, yellow is elsewhere in the title.").font(JT.body(14)).foregroundColor(JT.muted)
            HStack {
                TextField("Your guess", text: Binding(get: { typed }, set: { typed = String($0.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(letters.count)) }))
                    .textFieldStyle(.roundedBorder).autocorrectionDisabled().textInputAutocapitalization(.characters)
                    .onSubmit { guess(answer, list, length: letters.count) }
                Button("Guess") { guess(answer, list, length: letters.count) }.buttonStyle(.borderedProminent)
            }
            if !note.isEmpty { Text(note).font(JT.body(14)).foregroundColor(JT.missing) }
        }
    }

    private func guess(_ answer: String, _ list: [String], length: Int) {
        guard typed.count == length else { note = "The title has \(length) letters."; return }
        note = ""; saved = saveToday(list + [typed], answer: answer); typed = ""
    }

    private func row(_ answer: String, _ text: String, scored: Bool) -> some View {
        let score = scored ? Engine.wordleScore(text, answer) : [], chars = Array(text)
        var next = 0
        let cells: [Int] = answer.map { c in if c == " " { return -1 }; defer { next += 1 }; return next }
        let side = min(36, 330 / CGFloat(max(cells.count, 1)) - 4) // long titles shrink to fit the screen
        return HStack(spacing: 4) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, n in
                if n < 0 { Color.clear.frame(width: side / 3, height: side) } else {
                    let letter = n < chars.count ? String(chars[n]) : ""
                    Text(letter).font(JT.body(side * 0.5, .heavy)).foregroundColor(.white).frame(width: side, height: side)
                        .background(RoundedRectangle(cornerRadius: 6).fill(n < score.count ? [tileGrey, tileYellow, tileGreen][score[n]] : Color.white.opacity(0.05)))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(scored ? 0 : letter.isEmpty ? 0.15 : 0.5), lineWidth: 1.5))
                }
            }
        }
    }
}

// MARK: - Tier list

struct PhoneTierList: View {
    @EnvironmentObject private var store: TVStore
    @AppStorage(TVSync.listsKey) private var raw = ""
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
        let byId = Dictionary(store.catalog.indices.map { (store.catalog[$0].id, $0) }, uniquingKeysWith: { a, _ in a })
        Page(title: "Tier list") {
            HStack {
                Menu { ForEach(lists) { l in Button(l.name) { pickId = l.id } } } label: { Label(list.name, systemImage: "list.number") }
                Spacer()
                Button { let n = TierList(name: "Tier list \(lists.count + 1)"); save(new: n); pickId = n.id } label: { Label("New", systemImage: "plus") }
            }
            ForEach(Array(tiers.enumerated()), id: \.offset) { n, t in
                HStack(alignment: .top, spacing: 10) {
                    Text(t).font(JT.marker(26)).foregroundColor(.black).frame(width: 48, height: 48).background(RoundedRectangle(cornerRadius: 10).fill(colors[n]))
                    let row = (n < list.rows.count ? list.rows[n] : []).compactMap { byId[$0] }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(row, id: \.self) { i in Button { choosing = i } label: { Artwork(song: i, side: 48, radius: 8) } }
                            if row.isEmpty { Text("Nothing here yet").font(JT.body(13)).foregroundColor(JT.muted).frame(height: 48) }
                        }
                    }
                }
            }
            Text("Your songs: tap one to rank it").font(JT.body(15, .semibold)).foregroundColor(JT.muted).padding(.top)
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(store.ownedSorted.filter { !placed.contains(store.catalog[$0].id) }, id: \.self) { i in PhoneSongRow(song: i) { choosing = i } }
            }
        }
        .confirmationDialog(choosing.map { store.catalog[$0].name } ?? "", isPresented: Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } }), titleVisibility: .visible) {
            ForEach(Array(tiers.enumerated()), id: \.offset) { n, t in Button("Tier \(t)") { if let i = choosing { set(i, n) }; choosing = nil } }
            if let i = choosing, placed.contains(store.catalog[i].id) { Button("Take it off the list", role: .destructive) { set(i, nil); choosing = nil } }
        }
    }
}
