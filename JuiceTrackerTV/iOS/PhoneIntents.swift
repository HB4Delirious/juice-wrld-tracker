import AppIntents

// Siri and Shortcuts on iPhone, as on the Mac (NativeMore.swift): play an era or a song, what's playing, and open
// today's Heardle or Wordle. Shuffle, play/pause and next are in Shared/PlayIntents.swift (the widgets use them too).

struct PlayEraIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play an Era"
    static let description = IntentDescription("Shuffles your songs from one era in Juice Tracker.")
    @Parameter(title: "Era") var era: String

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard await PlayActions.ready() else { return .result(dialog: "Sign in to Plex in Juice Tracker first.") }
        let store = TVStore.shared
        let mine = Set(store.ownedSorted.map { Engine.eraName(store.catalog[$0]) }).filter { $0 != Engine.noEra }.sorted()
        let fits = Engine.erasNamed(era, eras: mine.map { (name: $0, full: store.eras[$0]?.description ?? "") })
        guard fits.count == 1 else {
            let text = fits.isEmpty
                ? "You don't have songs from an era called \(era). You have \(mine.prefix(6).joined(separator: ", "))\(mine.count > 6 ? ", and more" : "")."
                : "Which one: \(fits.prefix(6).joined(separator: ", "))?"
            return .result(dialog: IntentDialog(stringLiteral: text))
        }
        TVPlayer.shared.play(store.ownedSorted.filter { Engine.eraName(store.catalog[$0]) == fits[0] }.shuffled())
        return .result(dialog: IntentDialog(stringLiteral: "Playing songs from \(fits[0])."))
    }
}

struct PlaySongIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Play a Song"
    static let description = IntentDescription("Plays a Juice WRLD song from your library by its title.")
    @Parameter(title: "Song") var song: String

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard await PlayActions.ready() else { return .result(dialog: "Sign in to Plex in Juice Tracker first.") }
        let store = TVStore.shared, key = Engine.normalize(song)
        let names = store.ownedSorted.map { Engine.normalize(store.catalog[$0].name) }
        guard !key.isEmpty, let hit = names.firstIndex(of: key) ?? names.firstIndex(where: { $0.contains(key) }) else {
            return .result(dialog: IntentDialog(stringLiteral: "\(song) isn't in your library."))
        }
        TVPlayer.shared.play(store.ownedSorted, at: hit)
        return .result(dialog: IntentDialog(stringLiteral: "Playing \(store.catalog[store.ownedSorted[hit]].name)."))
    }
}

struct WhatsPlayingIntent: AppIntent {
    static let title: LocalizedStringResource = "What's Playing in Juice Tracker"
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let p = TVPlayer.shared, title = p.current.map { TVStore.shared.catalog[$0].name }
        let text = title.map { p.playing ? "\($0) by Juice WRLD." : "\($0) by Juice WRLD is paused." } ?? "Nothing is playing."
        return .result(value: title ?? "", dialog: IntentDialog(stringLiteral: text))
    }
}

enum DailyGame: String, AppEnum {
    case heardle, wordle
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Daily game"
    static let caseDisplayRepresentations: [DailyGame: DisplayRepresentation] = [.heardle: "Heardle", .wordle: "Wordle"]
}

struct OpenDailyGameIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Today's Game"
    static let description = IntentDescription("Opens today's Heardle or Wordle in Juice Tracker.")
    static let openAppWhenRun = true
    @Parameter(title: "Game", default: .heardle) var game: DailyGame

    @MainActor func perform() async throws -> some IntentResult {
        PhoneNav.shared.open(game.rawValue)
        return .result()
    }
}

struct JuiceTrackerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ShuffleAllIntent(), phrases: ["Shuffle \(.applicationName)", "Play music in \(.applicationName)"],
                    shortTitle: "Shuffle", systemImageName: "shuffle")
        AppShortcut(intent: PlayEraIntent(), phrases: ["Play an era in \(.applicationName)"], shortTitle: "Play an Era", systemImageName: "square.stack")
        AppShortcut(intent: PlaySongIntent(), phrases: ["Play a song in \(.applicationName)"], shortTitle: "Play a Song", systemImageName: "music.note")
        AppShortcut(intent: WhatsPlayingIntent(), phrases: ["What's playing in \(.applicationName)"], shortTitle: "What's Playing", systemImageName: "waveform")
        AppShortcut(intent: TogglePlayIntent(), phrases: ["Pause \(.applicationName)", "Resume \(.applicationName)"], shortTitle: "Play or Pause", systemImageName: "playpause")
        AppShortcut(intent: NextSongIntent(), phrases: ["Next song in \(.applicationName)"], shortTitle: "Next Song", systemImageName: "forward")
        AppShortcut(intent: OpenDailyGameIntent(), phrases: ["Start my \(\.$game) in \(.applicationName)", "Open \(\.$game) in \(.applicationName)"],
                    shortTitle: "Today's Game", systemImageName: "gamecontroller")
    }
}
