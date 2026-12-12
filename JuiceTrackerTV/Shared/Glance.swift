import ActivityKit
import Foundation

// Shared by the iPhone app and its widgets (project.yml): what the widgets show, and the party's Live Activity.

/// What the widgets show, written by the app into the App Group's folder. A free developer team can't provision an
/// App Group on a device, so there the folder is missing, `read()` is nil, and the widgets show their fallback
/// (their buttons still work: they run in the app).
struct Glance: Codable, Equatable {
    var song: String?
    var era: String?
    var playing = false
    var have = 0
    var total = 0
    var heardle: String?   // "Not played yet", "Got it in 3", "Missed it"
    var wordle: String?
    var at = Date()        // the game lines are today's only

    static let group = "group.com.hb4delirious.juicetracker"
    private static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent("glance.json")
    }
    static func read() -> Glance? { file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Glance.self, from: $0) } }
    func write() { if let f = Self.file, let d = try? JSONEncoder().encode(self) { try? d.write(to: f, options: .atomic) } }
}

/// The Lock Screen and Dynamic Island card of an Apple TV party game this phone joined.
struct PartyActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var round: Int
        var line: String      // the question, or how the last round went
        var score: Int
        var rank: Int         // 1 is first; 0 before any scores
        var players: Int
    }
    var tv: String
    var game: String
}
