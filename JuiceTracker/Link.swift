import Combine
import Foundation
import Network

// Link (docs/link.md): the Mac, Apple TV and iPhone apps find each other on the home network with Bonjour and swap
// newline-delimited JSON over TCP. Sync rides on it (SyncStore below), and so do Play on TV and the party games.
// Shared by every Apple app, like Engine.swift.

@MainActor final class DeviceLink: ObservableObject {
    static let shared = DeviceLink()
    static let service = "_juicetracker._tcp"

    struct Peer: Identifiable, Equatable {
        let id: String, kind: String, name: String
        static func == (a: Peer, b: Peer) -> Bool { a.id == b.id }
    }

    @Published private(set) var peers: [Peer] = []
    /// This device's id: made once, kept forever.
    let id: String = {
        if let id = UserDefaults.standard.string(forKey: "linkDeviceId") { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: "linkDeviceId")
        return id
    }()
    private(set) var kind = ""
    private(set) var name = ""

    private var listener: NWListener?
    private var browser: NWBrowser?
    private var conns: [ObjectIdentifier: Conn] = [:]
    private var endpoints: [String: NWEndpoint] = [:]   // peers we connect to (our id sorts lower), by id
    private var handlers: [String: [(Peer, [String: Any]) -> Void]] = [:]
    private var connectHandlers: [(Peer) -> Void] = []

    /// Starts listening and looking for the other apps. `kind` is mac, tv or phone.
    func start(kind: String, name: String) {
        guard listener == nil else { return }
        self.kind = kind; self.name = name
        guard let l = try? NWListener(using: .tcp) else { return }
        l.service = NWListener.Service(name: name, type: Self.service, domain: nil, txtRecord: NWTXTRecord(["id": id, "kind": kind, "v": "1"]))
        l.newConnectionHandler = { c in MainActor.assumeIsolated { DeviceLink.shared.adopt(c, peerId: nil) } }
        l.stateUpdateHandler = { state in
            if case .failed = state { MainActor.assumeIsolated { DeviceLink.shared.restart() } }
        }
        l.start(queue: .main)
        listener = l
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: Self.service, domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { results, _ in MainActor.assumeIsolated { DeviceLink.shared.found(results) } }
        b.start(queue: .main)
        browser = b
    }

    /// Runs `handler` for every message of `type` from a peer.
    func on(_ type: String, _ handler: @escaping (Peer, [String: Any]) -> Void) { handlers[type, default: []].append(handler) }
    /// Runs `handler` each time a device says hello.
    func onConnect(_ handler: @escaping (Peer) -> Void) { connectHandlers.append(handler) }

    func send(_ message: [String: Any], to peer: Peer) { conns.values.first { $0.peer == peer }?.send(message) }
    /// Sends to every device of the given kinds (all devices when nil).
    func broadcast(_ message: [String: Any], kinds: Set<String>? = nil) {
        for c in conns.values { if let p = c.peer, kinds?.contains(p.kind) ?? true { c.send(message) } }
    }

    // MARK: Connections

    private func restart() {
        listener?.cancel(); browser?.cancel(); listener = nil; browser = nil
        conns.values.forEach { $0.nw.cancel() }; conns = [:]; peers = []
        let (k, n) = (kind, name)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { DeviceLink.shared.start(kind: k, name: n) }
    }

    private func found(_ results: Set<NWBrowser.Result>) {
        var seen: [String: NWEndpoint] = [:]
        for r in results {
            guard case let .bonjour(txt) = r.metadata, let pid = txt["id"], txt["v"] == "1", pid != id,
                  Array(id.utf8).lexicographicallyPrecedes(Array(pid.utf8)) else { continue } // the lower id connects
            seen[pid] = r.endpoint
        }
        endpoints = seen
        for (pid, endpoint) in seen where !conns.values.contains(where: { $0.peerId == pid }) {
            adopt(NWConnection(to: endpoint, using: .tcp), peerId: pid)
        }
    }

    private func adopt(_ nw: NWConnection, peerId: String?) {
        let c = Conn(nw, peerId: peerId)
        conns[ObjectIdentifier(c)] = c
        nw.stateUpdateHandler = { state in
            MainActor.assumeIsolated {
                switch state {
                case .ready: c.send(["type": "hello", "id": DeviceLink.shared.id, "kind": DeviceLink.shared.kind, "name": DeviceLink.shared.name, "v": 1]); c.receive()
                case .failed, .cancelled: DeviceLink.shared.drop(c)
                default: break
                }
            }
        }
        c.onMessage = { msg in DeviceLink.shared.handle(msg, from: c) }
        c.onClose = { DeviceLink.shared.drop(c) }
        nw.start(queue: .main)
    }

    private func drop(_ c: Conn) {
        guard conns.removeValue(forKey: ObjectIdentifier(c)) != nil else { return }
        c.nw.cancel()
        if let p = c.peer, !conns.values.contains(where: { $0.peer == p }) { peers.removeAll { $0 == p } }
        // try again in a bit while the other device is still on the network
        if let pid = c.peerId ?? c.peer?.id, endpoints[pid] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                let link = DeviceLink.shared
                if let e = link.endpoints[pid], !link.conns.values.contains(where: { $0.peerId == pid || $0.peer?.id == pid }) {
                    link.adopt(NWConnection(to: e, using: .tcp), peerId: pid)
                }
            }
        }
    }

    private func handle(_ msg: [String: Any], from c: Conn) {
        guard let type = msg["type"] as? String else { return }
        if type == "hello" {
            guard msg["v"] as? Int == 1, let pid = msg["id"] as? String, pid != id else { c.nw.cancel(); return }
            let p = Peer(id: pid, kind: msg["kind"] as? String ?? "", name: msg["name"] as? String ?? "")
            for old in conns.values where old !== c && (old.peer == p) { drop(old) } // it reconnected
            c.peer = p
            peers.removeAll { $0 == p }; peers.append(p)
            connectHandlers.forEach { $0(p) }
            return
        }
        guard let p = c.peer else { return }
        handlers[type]?.forEach { $0(p, msg) }
    }

    /// One TCP connection: JSON lines in and out.
    private final class Conn {
        let nw: NWConnection
        let peerId: String?    // set when we dialled it
        var peer: Peer?        // set by its hello
        var onMessage: (([String: Any]) -> Void)?
        var onClose: (() -> Void)?
        private var buffer = Data()

        init(_ nw: NWConnection, peerId: String?) { self.nw = nw; self.peerId = peerId }

        func send(_ message: [String: Any]) {
            guard var data = try? JSONSerialization.data(withJSONObject: message) else { return }
            data.append(0x0A)
            nw.send(content: data, completion: .contentProcessed { _ in })
        }

        func receive() {
            nw.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, done, error in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let data { self.buffer.append(data) }
                    while let nl = self.buffer.firstIndex(of: 0x0A) {
                        let line = self.buffer[self.buffer.startIndex..<nl]
                        self.buffer.removeSubrange(self.buffer.startIndex...nl)
                        if let msg = try? JSONSerialization.jsonObject(with: line) as? [String: Any] { self.onMessage?(msg) }
                    }
                    if self.buffer.count > 8 << 20 || done || error != nil { self.onClose?(); return } // too long, or closed
                    self.receive()
                }
            }
        }
    }
}

// MARK: - Sync

/// Your collection, the same on every device (docs/link.md). Each app says which keys it holds (`scope`), how to read
/// them (`read`) and how to write back what another device changed (`write`), and calls `changed()` after any local
/// edit. Changes are stamped with the time and this device, saved, and sent to every device 2 seconds later.
@MainActor final class SyncStore: ObservableObject {
    static let shared = SyncStore()

    @Published private(set) var lastSync: Date?
    @Published var on = UserDefaults.standard.object(forKey: "syncOn") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(on, forKey: "syncOn")
            if on { stamp(); DeviceLink.shared.broadcast(["type": "sync", "entries": entries]) } // catch up both ways
        }
    }
    private(set) var entries: [String: [String: Any]] = [:]
    private var file: URL?
    private var scope: [String] = []
    private var read: () -> [String: Any] = { [:] }
    private var write: ([String: Any?]) -> Void = { _ in }
    private var pending: DispatchWorkItem?

    /// Starts syncing; `file` is where this device keeps the entries.
    func start(file: URL, scope: [String], read: @escaping () -> [String: Any], write: @escaping ([String: Any?]) -> Void) {
        self.file = file; self.scope = scope; self.read = read; self.write = write
        let saved = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        entries = (saved ?? [:]).compactMapValues { $0 as? [String: Any] } // one bad entry doesn't empty the rest
        if let t = UserDefaults.standard.object(forKey: "syncLast") as? Date { lastSync = t }
        stamp(first: saved == nil) // the first time, what's already here is stamped as old, so it never beats another device's edits
        DeviceLink.shared.onConnect { peer in
            guard SyncStore.shared.on else { return }
            SyncStore.shared.stamp()
            DeviceLink.shared.send(["type": "sync", "entries": SyncStore.shared.entries], to: peer)
        }
        DeviceLink.shared.on("sync") { _, msg in SyncStore.shared.merge((msg["entries"] as? [String: Any] ?? [:]).compactMapValues { $0 as? [String: Any] }) }
    }

    /// Call after any local change to synced data.
    func changed() {
        guard file != nil, pending == nil else { return } // at most one send per 2 seconds, however many changes
        let work = DispatchWorkItem { SyncStore.shared.pending = nil; SyncStore.shared.sendAll() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private func sendAll() {
        guard file != nil, stamp(), on else { return } // stamped even while off, so edits then keep their real times
        DeviceLink.shared.broadcast(["type": "sync", "entries": entries])
    }

    @discardableResult private func stamp(first: Bool = false) -> Bool {
        let now = first ? 0 : Int64(Date().timeIntervalSince1970 * 1000)
        let r = Engine.syncStamp(entries, current: read(), scope: scope, device: DeviceLink.shared.id, now: now)
        if !r.stamped.isEmpty { entries = r.entries; save() }
        return !r.stamped.isEmpty
    }

    private func merge(_ remote: [String: [String: Any]]) {
        guard on else { return }
        stamp() // local edits not sent yet get their times first, so they compete fairly
        let r = Engine.syncMerge(entries, remote)
        lastSync = Date(); UserDefaults.standard.set(lastSync, forKey: "syncLast")
        guard !r.changed.isEmpty else { return }
        entries = r.entries; save()
        var changes: [String: Any?] = [:]
        for key in r.changed where scope.contains(where: { key.hasPrefix($0) }) {
            changes.updateValue(r.entries[key]?["del"] as? Bool == true ? nil : r.entries[key]?["v"], forKey: key) // nil: removed
        }
        if !changes.isEmpty { write(changes) }
    }

    private func save() {
        guard let file, let data = try? JSONSerialization.data(withJSONObject: entries) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
