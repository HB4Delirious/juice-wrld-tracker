import ImageIO
import SwiftUI

/// Pictures fetched once, shrunk to about the size shown and kept in memory. A picture many rows share (most songs
/// use their era's cover) is downloaded once, however many rows ask at the same time.
@MainActor enum ArtCache {
    private static let cache = NSCache<NSString, UIImage>()
    private static var loading: [String: Task<UIImage?, Never>] = [:]

    static func image(_ url: URL, side: CGFloat) async -> UIImage? {
        let px = side <= 110 ? 240 : side <= 320 ? 640 : 1200 // a few sizes, so lists share their pictures
        let key = "\(px)|\(url.absoluteString)"
        if let hit = cache.object(forKey: key as NSString) { return hit }
        if let task = loading[key] { return await task.value }
        let task = Task.detached(priority: .utility) { () -> UIImage? in
            guard let (data, _) = try? await URLSession.shared.data(from: url), let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: px,
                                                                         kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
            return UIImage(cgImage: cg)
        }
        loading[key] = task
        let image = await task.value
        loading[key] = nil
        if let image { cache.setObject(image, forKey: key as NSString) }
        return image
    }
}

/// A song's artwork: your Plex album art when you have the song, else the site's picture. The era's sticker shows until
/// it arrives (or when there is none).
struct Artwork: View {
    let song: Int
    var side: CGFloat
    var radius: CGFloat?
    @EnvironmentObject private var store: TVStore
    @State private var image: UIImage?

    var body: some View {
        let r = radius ?? side * 0.14, url = store.art(song)
        ZStack {
            RoundedRectangle(cornerRadius: r).fill(LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing))
            if let image {
                Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
            } else if store.catalog.indices.contains(song) {
                Image(eraSticker(store.catalog[song].era, fallback: song)).resizable().scaledToFit().padding(side * 0.2)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: r))
        .overlay(RoundedRectangle(cornerRadius: r).stroke(Color.white.opacity(0.12)))
        .task(id: url) {
            image = nil
            guard let url, let found = await ArtCache.image(url, side: side), !Task.isCancelled else { return } // the download outlives a cancel
            withAnimation(.easeOut(duration: 0.25)) { image = found }
        }
    }
}

/// A playlist's cover: its first four songs' artwork in a square, or the first one alone.
struct Mosaic: View {
    let songs: [Int]
    let side: CGFloat
    var body: some View {
        Group {
            if songs.count >= 4 {
                VStack(spacing: 0) {
                    HStack(spacing: 0) { Artwork(song: songs[0], side: side / 2, radius: 0); Artwork(song: songs[1], side: side / 2, radius: 0) }
                    HStack(spacing: 0) { Artwork(song: songs[2], side: side / 2, radius: 0); Artwork(song: songs[3], side: side / 2, radius: 0) }
                }
            } else if let first = songs.first {
                Artwork(song: first, side: side, radius: 0)
            }
        }
        .frame(width: side, height: side).clipShape(RoundedRectangle(cornerRadius: side * 0.08))
    }
}
