import AVFoundation
import MediaPlayer
import SwiftUI

/// Plays songs streamed from Plex: a queue, the Siri Remote's play/pause and skip, the Now Playing screen, and a play
/// marked on the server when a song ends. Clips for the games play on their own player, so they don't touch the queue.
@MainActor final class TVPlayer: ObservableObject {
    static let shared = TVPlayer()

    @Published private(set) var queue: [Int] = []
    @Published private(set) var index = 0
    @Published private(set) var playing = false
    /// Where the song is, in its own object: it ticks 10 times a second, and only the lyrics and progress bar watch it.
    let clock = PlayClock()
    var time: Double { clock.time }
    @Published private(set) var length: Double = 0
    @Published private(set) var cover: UIImage?
    @Published private(set) var palette = CoverPalette.fallback
    @Published private(set) var picked = 0 // goes up each time you pick songs to play; the app then shows the Player

    private let player = AVPlayer()
    private let clipPlayer = AVPlayer()
    private var clipEnd: Any?
    private var endObserver: NSObjectProtocol?
    private var startAt: Double = 0   // where the next song loaded starts (a lyric search hit starts at its line)

    var current: Int? { queue.indices.contains(index) ? queue[index] : nil }
    var upNext: [Int] { Array(queue.dropFirst(index + 1)) }

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.clock.time = t.seconds.isFinite ? t.seconds : 0 }
        }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, (note.object as? AVPlayerItem) === self.player.currentItem else { return }
                if let i = self.current, let t = TVStore.shared.trackFor[i] { Plex.scrobble(t.key) }
                self.next()
            }
        }
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in self?.resume(); return .success }
        center.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in self?.toggle(); return .success }
        center.nextTrackCommand.addTarget { [weak self] _ in self?.next(); return .success }
        center.previousTrackCommand.addTarget { [weak self] _ in self?.previous(); return .success }
    }

    func play(_ songs: [Int], at start: Int = 0, from seconds: Double = 0) {
        let playable = songs.filter { TVStore.shared.trackFor[$0] != nil }
        guard !playable.isEmpty else { return }
        let first = songs.indices.contains(start) ? playable.firstIndex(of: songs[start]) ?? 0 : 0
        queue = playable; index = first; picked += 1; startAt = seconds
        load()
    }
    func toggle() { playing ? pause() : resume() }
    func pause() { player.pause(); playing = false; updateNowPlaying() }
    func resume() { guard current != nil else { return }; stopClip(); player.play(); playing = true; updateNowPlaying() }
    func next() {
        guard index + 1 < queue.count else { player.pause(); playing = false; player.seek(to: .zero); updateNowPlaying(); return }
        index += 1; load()
    }
    func previous() {
        if time > 3 || index == 0 { player.seek(to: .zero); return }
        index -= 1; load()
    }
    func seek(to seconds: Double) { clock.time = seconds; player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600)) }
    func seek(by seconds: Double) { player.seek(to: CMTime(seconds: max(0, time + seconds), preferredTimescale: 600)) }

    private func load() {
        guard let i = current, let t = TVStore.shared.trackFor[i] else { return }
        stopClip()
        length = t.seconds; clock.time = startAt; cover = nil
        if let url = Plex.streamURL(t) ?? demoURL(i) {
            let item = AVPlayerItem(url: url)
            player.replaceCurrentItem(with: item)
            if startAt > 0 { player.seek(to: CMTime(seconds: startAt, preferredTimescale: 600)) }
            player.play(); playing = true
            // the meter listens to the song, so the player's visuals move with it
            Task { if let mix = await LevelMeter.shared.mix(for: item.asset), player.currentItem === item { item.audioMix = mix } }
        }
        startAt = 0
        updateNowPlaying()
        Task {
            guard let art = TVStore.shared.art(i), let image = await ArtCache.image(art, side: 600), current == i else { return }
            cover = image
            withAnimation(.easeInOut(duration: 1.2)) { palette = CoverPalette(image: image) }
            var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    }

    /// Debug builds launched with -demo (no Plex in the simulator) play the site's file of the song instead.
    private func demoURL(_ i: Int) -> URL? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo") { return URL(string: Engine.fileUrl(TVStore.shared.catalog[i])) }
        #endif
        return nil
    }

    private func updateNowPlaying() {
        guard let i = current else { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; return }
        let s = TVStore.shared.catalog[i]
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyTitle] = s.name
        info[MPMediaItemPropertyArtist] = "Juice WRLD"
        info[MPMediaItemPropertyAlbumTitle] = Engine.eraName(s)
        info[MPMediaItemPropertyPlaybackDuration] = length
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = time
        info[MPNowPlayingInfoPropertyPlaybackRate] = playing ? 1 : 0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: Game clips

    /// Plays `seconds` of a song from `from` (the music pauses while it does).
    func clip(_ song: Int, from: Double, seconds: Double) {
        guard let t = TVStore.shared.trackFor[song], let url = Plex.streamURL(t) else { return }
        if playing { pause() }
        stopClip()
        clipPlayer.replaceCurrentItem(with: AVPlayerItem(url: url))
        let end = CMTime(seconds: from + seconds, preferredTimescale: 600)
        clipEnd = clipPlayer.addBoundaryTimeObserver(forTimes: [NSValue(time: end)], queue: .main) { [weak self] in
            MainActor.assumeIsolated { self?.clipPlayer.pause() }
        }
        clipPlayer.seek(to: CMTime(seconds: from, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in self?.clipPlayer.play() }
        }
    }
    func stopClip() {
        clipPlayer.pause()
        if let clipEnd { clipPlayer.removeTimeObserver(clipEnd); self.clipEnd = nil }
    }
}

final class PlayClock: ObservableObject {
    @Published var time: Double = 0
}
