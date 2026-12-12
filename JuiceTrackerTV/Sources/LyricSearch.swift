import SwiftUI

// Search by a line you half-remember: the site's lyric search (Engine.searchLyrics), shown under the title matches
// on the TV's Search and the iPhone's Library. Picking a song you have starts it at that line.

@MainActor final class LyricSearch: ObservableObject {
    struct Hit { let hit: Engine.LyricHit; let song: Int? }   // song: its place in the catalog, if it's there
    @Published private(set) var hits: [Hit] = []

    func run(_ query: String, store: TVStore) async {
        let q = query.trimmingCharacters(in: .whitespaces)
        hits = [] // the last query's lines don't belong under this one
        guard q.count >= 3 else { return }
        try? await Task.sleep(nanoseconds: 400_000_000) // while typing, search when it pauses
        guard !Task.isCancelled, let found = try? await Engine.searchLyrics(q), !Task.isCancelled else { return }
        let index = Dictionary(store.catalog.indices.map { (store.catalog[$0].id, $0) }, uniquingKeysWith: { a, _ in a })
        hits = found.map { Hit(hit: $0, song: index[$0.id]) }
    }
}

struct LyricResults: View {
    let hits: [LyricSearch.Hit]
    @EnvironmentObject private var store: TVStore

    #if os(tvOS)
    private let big = true
    #else
    private let big = false
    #endif

    var body: some View {
        if !hits.isEmpty {
            VStack(alignment: .leading, spacing: big ? 24 : 10) {
                Text("In the lyrics").font(JT.marker(big ? 40 : 24)).foregroundColor(JT.mist)
                ForEach(hits.indices, id: \.self) { n in row(hits[n]) }
            }
        }
    }

    @ViewBuilder private func row(_ h: LyricSearch.Hit) -> some View {
        let owned = h.song.map { store.trackFor[$0] != nil } ?? false
        let button = Button {
            if let i = h.song { TVPlayer.shared.play([i], from: h.hit.at ?? 0) }
        } label: {
            HStack(spacing: big ? 24 : 12) {
                if let i = h.song { Artwork(song: i, side: big ? 110 : 52) }
                VStack(alignment: .leading, spacing: big ? 6 : 3) {
                    Text(h.hit.name).font(JT.body(big ? 26 : 16, .semibold)).foregroundColor(JT.mist).lineLimit(1)
                    if !h.hit.line.isEmpty {
                        Text("\u{201C}\(h.hit.line)\u{201D}").font(JT.body(big ? 22 : 14).italic()).foregroundColor(JT.muted).lineLimit(2)
                    }
                    if !owned { Text("Not in your library").font(JT.body(big ? 19 : 12)).foregroundColor(JT.muted.opacity(0.7)) }
                }
                Spacer(minLength: 0)
                if owned { Image(systemName: "play.fill").foregroundColor(JT.lavender) }
            }
            .padding(big ? 18 : 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(!owned)
        #if os(tvOS)
        button.buttonStyle(.card)
        #else
        button.buttonStyle(.plain).card(14)
        #endif
    }
}
