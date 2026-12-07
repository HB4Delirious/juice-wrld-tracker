import Foundation

/// What the TV app leaves in the App Group for the Top Shelf extension to show (the extension only reads it).
struct Shelf: Codable {
    struct Item: Codable { let title: String; let image: URL?; let link: URL }
    struct Section: Codable { let title: String; let items: [Item] }
    var sections: [Section]

    static let group = "group.com.hb4delirious.juicetracker"
    static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent("topshelf.json")
    }
}
