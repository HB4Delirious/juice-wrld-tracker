import AppIntents

// Shuffle, play/pause and next: Siri, Shortcuts, the widgets' buttons and the Watch all use these. They're audio
// playback intents, so even from a widget they run in the app (which plays the music); the widget only needs the type,
// and its copy (built with WIDGET) does nothing.

struct ShuffleAllIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Shuffle Juice Tracker"
    static let description = IntentDescription("Shuffles every song in your library.")
    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGET
        await PlayActions.shuffle()
        #endif
        return .result()
    }
}

struct TogglePlayIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play or Pause Juice Tracker"
    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGET
        await PlayActions.toggle()
        #endif
        return .result()
    }
}

struct NextSongIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Next Song in Juice Tracker"
    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGET
        TVPlayer.shared.next()
        #endif
        return .result()
    }
}

#if !WIDGET
/// The actions behind the intents, also used by the Watch. Started from a widget or Siri the app may have just
/// launched in the background, so the library loads first.
@MainActor enum PlayActions {
    static func ready() async -> Bool {
        if TVStore.shared.trackFor.isEmpty { await TVStore.shared.load() }
        // a load already running (the app's own, or CarPlay's) returns at once above: wait for it, up to 30 seconds
        for _ in 0..<60 where TVStore.shared.busy && TVStore.shared.trackFor.isEmpty { try? await Task.sleep(nanoseconds: 500_000_000) }
        return !TVStore.shared.trackFor.isEmpty
    }
    static func shuffle() async {
        guard await ready() else { return }
        TVPlayer.shared.play(TVStore.shared.ownedSorted.shuffled())
    }
    static func toggle() async {
        if TVPlayer.shared.current == nil { await shuffle() } else { TVPlayer.shared.toggle() }
    }
}
#endif
