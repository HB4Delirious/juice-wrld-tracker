import Foundation
import Security

/// Plex on the TV: signing in with a code at plex.tv/link (no typing a token with the remote), finding your server,
/// and reading its music: tracks, playlists and play counts. Songs stream straight from the server.
enum Plex {
    struct Failure: LocalizedError { let errorDescription: String? }
    /// A music track on the server, and the file it plays (matched to the catalog by its title and file name).
    struct Track: Hashable {
        let key: String, title: String, artist: String, file: String, part: String, thumb: String
        let plays: Int, lastPlayed: Int, seconds: Double
    }

    static var clientID: String {
        if let id = UserDefaults.standard.string(forKey: "plexClient") { return id }
        let id = UUID().uuidString; UserDefaults.standard.set(id, forKey: "plexClient"); return id
    }
    static var server: String { UserDefaults.standard.string(forKey: "plexServer") ?? "" }
    static var serverName: String { UserDefaults.standard.string(forKey: "plexServerName") ?? "" }
    // only a token that was read is kept: a read can fail while the phone is locked (an intent or CarPlay starting the app)
    private static var memo: String?
    private static let memoLock = NSLock()
    static var token: String? {
        memoLock.lock(); defer { memoLock.unlock() }
        if let memo { return memo }
        memo = Keychain.read("plex-token")
        if let memo, !UserDefaults.standard.bool(forKey: "plexTokenAfterUnlock") { // saved before it was readable while locked
            Keychain.write("plex-token", memo); UserDefaults.standard.set(true, forKey: "plexTokenAfterUnlock")
        }
        return memo
    }
    private static func forget() { memoLock.lock(); memo = nil; memoLock.unlock() }
    static var signedIn: Bool { !server.isEmpty && token != nil }

    private static func request(_ url: URL, method: String = "GET", token: String? = nil, timeout: TimeInterval = 20) async throws -> Any {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Juice Tracker", forHTTPHeaderField: "X-Plex-Product")
        req.setValue(clientID, forHTTPHeaderField: "X-Plex-Client-Identifier")
        if let token { req.setValue(token, forHTTPHeaderField: "X-Plex-Token") }
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw Failure(errorDescription: "Plex didn't accept the sign-in. Sign in again in Settings.") }
        guard (200..<300).contains(status) else { throw Failure(errorDescription: "Plex answered \(status).") }
        return data.isEmpty ? [:] : try JSONSerialization.jsonObject(with: data)
    }

    // MARK: Signing in

    /// A code to enter at plex.tv/link; poll `linked(pin:)` until it gives the token.
    static func startLink() async throws -> (id: Int, code: String) {
        let json = try await request(URL(string: "https://plex.tv/api/v2/pins")!, method: "POST") as? [String: Any] ?? [:]
        guard let id = json["id"] as? Int, let code = json["code"] as? String else { throw Failure(errorDescription: "Plex didn't give a code. Try again.") }
        return (id, code)
    }
    static func linked(pin: Int) async throws -> String? {
        let json = try await request(URL(string: "https://plex.tv/api/v2/pins/\(pin)")!) as? [String: Any] ?? [:]
        return (json["authToken"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
    /// Finds your Plex Media Server and a connection to it that answers (secure ones first, then local ones).
    static func connect(userToken: String) async throws {
        let list = try await request(URL(string: "https://plex.tv/api/v2/resources?includeHttps=1")!, token: userToken) as? [[String: Any]] ?? []
        let servers = list.filter { ($0["provides"] as? String ?? "").contains("server") }
        for s in servers {
            let token = s["accessToken"] as? String ?? userToken
            let connections = (s["connections"] as? [[String: Any]] ?? [])
                .sorted { a, b in
                    let sa = (a["protocol"] as? String == "https" ? 0 : 1) + (a["local"] as? Bool == true ? 0 : 2)
                    let sb = (b["protocol"] as? String == "https" ? 0 : 1) + (b["local"] as? Bool == true ? 0 : 2)
                    return sa < sb
                }
                .compactMap { $0["uri"] as? String }
            for uri in connections {
                guard let url = URL(string: uri + "/identity"), (try? await request(url, token: token, timeout: 6)) != nil else { continue }
                Keychain.write("plex-token", token); forget()
                UserDefaults.standard.set(uri, forKey: "plexServer")
                UserDefaults.standard.set(s["name"] as? String ?? "Plex", forKey: "plexServerName")
                return
            }
        }
        throw Failure(errorDescription: servers.isEmpty ? "This Plex account has no server." : "Your Plex server didn't answer from this Apple TV.")
    }
    static func signOut() {
        Keychain.write("plex-token", nil); forget()
        UserDefaults.standard.removeObject(forKey: "plexServer"); UserDefaults.standard.removeObject(forKey: "plexServerName")
    }

    // MARK: The server

    private static func call(_ path: String) async throws -> [String: Any] {
        guard let token, let url = URL(string: server + path) else { throw Failure(errorDescription: "Sign in to Plex in Settings first.") }
        let json = try await request(url, token: token) as? [String: Any] ?? [:]
        return json["MediaContainer"] as? [String: Any] ?? [:]
    }
    private static func track(_ t: [String: Any]) -> Track? {
        guard let key = t["ratingKey"] as? String, let part = ((t["Media"] as? [[String: Any]])?.first?["Part"] as? [[String: Any]])?.first,
              let partKey = part["key"] as? String else { return nil }
        return Track(key: key, title: t["title"] as? String ?? "", artist: t["grandparentTitle"] as? String ?? "", file: part["file"] as? String ?? "",
                     part: partKey, thumb: t["parentThumb"] as? String ?? t["thumb"] as? String ?? "",
                     plays: (t["viewCount"] as? NSNumber)?.intValue ?? 0, lastPlayed: (t["lastViewedAt"] as? NSNumber)?.intValue ?? 0,
                     seconds: ((t["duration"] as? NSNumber)?.doubleValue ?? 0) / 1000)
    }
    /// Every track in your music libraries.
    static func tracks() async throws -> [Track] {
        let dirs = try await call("/library/sections")["Directory"] as? [[String: Any]] ?? []
        var out: [Track] = []
        for d in dirs where d["type"] as? String == "artist" {
            guard let key = d["key"] as? String else { continue }
            out += (try await call("/library/sections/\(key)/all?type=10")["Metadata"] as? [[String: Any]] ?? []).compactMap(track)
        }
        return out
    }
    /// Every track play on the server since `start`, oldest first: the track's key and when it was played.
    static func history(since start: Date) async throws -> [(key: String, at: Date)] {
        var out: [(key: String, at: Date)] = [], from = 0
        while true {
            let page = try await call("/status/sessions/history/all?sort=viewedAt:asc&viewedAt%3E=\(Int(start.timeIntervalSince1970))"
                                      + "&X-Plex-Container-Start=\(from)&X-Plex-Container-Size=500")["Metadata"] as? [[String: Any]] ?? []
            for p in page where p["type"] as? String == "track" {
                if let key = p["ratingKey"] as? String, let at = (p["viewedAt"] as? NSNumber)?.doubleValue { out.append((key, Date(timeIntervalSince1970: at))) }
            }
            if page.count < 500 { return out }
            from += 500
        }
    }
    /// Your audio playlists, with their tracks' keys in order.
    static func playlists() async throws -> [(title: String, keys: [String])] {
        var out: [(String, [String])] = []
        for p in try await call("/playlists?playlistType=audio")["Metadata"] as? [[String: Any]] ?? [] {
            guard let key = p["ratingKey"] as? String else { continue }
            let items = try await call("/playlists/\(key)/items")["Metadata"] as? [[String: Any]] ?? []
            out.append((p["title"] as? String ?? "Playlist", items.compactMap { $0["ratingKey"] as? String }))
        }
        return out
    }
    /// Marks a track played on the server (play counts in Stats come from Plex).
    static func scrobble(_ key: String) {
        Task { _ = try? await call("/:/scrobble?key=\(key)&identifier=com.plexapp.plugins.library") }
    }

    static func streamURL(_ t: Track) -> URL? {
        guard let token else { return nil }
        return URL(string: server + t.part + "?X-Plex-Token=" + token)
    }
    static func artURL(_ t: Track) -> URL? {
        guard let token, !t.thumb.isEmpty, let thumb = t.thumb.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: server + "/photo/:/transcode?width=600&height=600&minSize=1&url=\(thumb)&X-Plex-Token=" + token)
    }
}

/// The Plex token, kept in the Keychain (never in plain settings).
enum Keychain {
    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "JuiceTrackerTV", kSecAttrAccount as String: key]
    }
    static func read(_ key: String) -> String? {
        var q = query(key); q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func write(_ key: String, _ value: String?) {
        SecItemDelete(query(key) as CFDictionary)
        guard let value else { return }
        var q = query(key); q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock // readable when an intent or CarPlay starts the app while locked
        SecItemAdd(q as CFDictionary, nil)
    }
}
