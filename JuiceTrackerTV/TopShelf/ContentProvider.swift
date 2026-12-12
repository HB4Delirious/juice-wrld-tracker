import TVServices

/// The row above Juice Tracker on the Apple TV home screen: recently played, most played and your playlists.
final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent() async -> TVTopShelfContent? {
        guard let file = Shelf.file, let data = try? Data(contentsOf: file),
              let shelf = try? JSONDecoder().decode(Shelf.self, from: data) else { return nil } // the app's own top shelf image
        let sections = shelf.sections.filter { !$0.items.isEmpty }.map { s in
            let section = TVTopShelfItemCollection<TVTopShelfSectionedItem>(items: s.items.enumerated().map { k, i in
                let item = TVTopShelfSectionedItem(identifier: "\(s.title)-\(k)")
                item.title = i.title
                item.imageShape = .square
                item.setImageURL(i.image, for: [.screenScale1x, .screenScale2x])
                item.playAction = TVTopShelfAction(url: i.link)
                item.displayAction = TVTopShelfAction(url: i.link)
                return item
            })
            section.title = s.title
            return section
        }
        return sections.isEmpty ? nil : TVTopShelfSectionedContent(sections: sections)
    }
}
