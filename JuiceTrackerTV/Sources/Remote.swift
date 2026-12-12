import Combine
import SwiftUI

/// Play on TV (docs/link.md: play, control, nowPlaying). On the Apple TV it plays what your Mac or phone sends and tells
/// them what's on; on the phone it sends songs to the TV and keeps the TV's state for the remote bar.
@MainActor final class TVRemote: ObservableObject {
    static let shared = TVRemote()

    struct Now: Equatable { var song: String?; var playing: Bool; var time: Double; var length: Double; var tv: String }
    @Published private(set) var now: Now?        // on the phone: what the TV is playing
    private var bag: Set<AnyCancellable> = []

    func start() {
        let link = DeviceLink.shared
        #if os(tvOS)
        link.on("play") { _, m in
            let store = TVStore.shared
            let index = Dictionary(store.catalog.indices.map { (store.catalog[$0].id, $0) }, uniquingKeysWith: { a, _ in a })
            let songs = (m["songs"] as? [String] ?? []).compactMap { index[$0] }
            let start = m["index"] as? Int ?? 0
            // from songs[index], or the next one this TV has in Plex
            guard let first = songs.indices.first(where: { $0 >= start && store.trackFor[songs[$0]] != nil }) else { return }
            TVPlayer.shared.play(songs, at: first)
            if first == start, let p = (m["position"] as? NSNumber)?.doubleValue, p > 0 { TVPlayer.shared.seek(to: p) }
        }
        link.on("control") { [weak self] _, m in
            let player = TVPlayer.shared
            switch m["action"] as? String {
            case "play": player.resume()
            case "pause": player.pause()
            case "toggle": player.toggle()
            case "next": player.next()
            case "previous": player.previous()
            case "seek": if let p = (m["position"] as? NSNumber)?.doubleValue { player.seek(to: p) }
            default: return
            }
            self?.announce()
        }
        link.onConnect { [weak self] peer in self?.announce(to: peer) }
        let p = TVPlayer.shared
        Publishers.Merge3(p.$index.map { _ in () }, p.$queue.map { _ in () }, p.$playing.map { _ in () })
            .debounce(for: .milliseconds(200), scheduler: RunLoop.main)
            .sink { [weak self] in self?.announce() }.store(in: &bag)
        Timer.publish(every: 5, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in if TVPlayer.shared.playing { self?.announce() } }.store(in: &bag)
        #else
        link.on("nowPlaying") { [weak self] peer, m in
            guard peer.kind == "tv" else { return }
            self?.now = Now(song: m["song"] as? String, playing: m["playing"] as? Bool ?? false, time: (m["time"] as? NSNumber)?.doubleValue ?? 0,
                            length: (m["length"] as? NSNumber)?.doubleValue ?? 0, tv: peer.id)
        }
        // the TV went away: drop its remote bar
        link.$peers.sink { [weak self] peers in if let tv = self?.now?.tv, !peers.contains(where: { $0.id == tv }) { self?.now = nil } }.store(in: &bag)
        #endif
    }

    #if os(tvOS)
    private func message() -> [String: Any] {
        let p = TVPlayer.shared
        return ["type": "nowPlaying", "song": p.current.map { TVStore.shared.catalog[$0].id } ?? NSNull(), "playing": p.playing, "time": p.time, "length": p.length]
    }
    private func announce(to peer: DeviceLink.Peer? = nil) {
        if let peer { DeviceLink.shared.send(message(), to: peer) } else { DeviceLink.shared.broadcast(message()) }
    }
    #else

    /// Sends the songs to the TV and pauses them here.
    func play(_ songs: [Int], at index: Int, position: Double, on tv: DeviceLink.Peer) {
        let catalog = TVStore.shared.catalog
        DeviceLink.shared.send(["type": "play", "songs": songs.map { catalog[$0].id }, "index": index, "position": position], to: tv)
        TVPlayer.shared.pause()
    }
    func control(_ action: String, position: Double? = nil) {
        guard let id = now?.tv, let tv = DeviceLink.shared.peers.first(where: { $0.id == id }) else { return }
        var m: [String: Any] = ["type": "control", "action": action]
        if let position { m["position"] = position }
        DeviceLink.shared.send(m, to: tv)
    }
    #endif
}
