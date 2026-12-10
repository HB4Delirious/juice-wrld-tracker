import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// The iPhone's widgets: Home Screen (small, medium) and Lock Screen, from what the app writes (Shared/Glance.swift),
// with shuffle / play / next buttons that run in the app. Also the party's Live Activity.

private let lime = Color(red: 201 / 255, green: 242 / 255, blue: 74 / 255)
private let pink = Color(red: 1, green: 106 / 255, blue: 213 / 255)
private let muted = Color(red: 195 / 255, green: 178 / 255, blue: 227 / 255)
private let rainbow = LinearGradient(colors: [Color(red: 1, green: 0.36, blue: 0.42), Color(red: 1, green: 0.63, blue: 0.29),
                                              Color(red: 1, green: 0.88, blue: 0.29), lime, Color(red: 0.31, green: 0.85, blue: 1),
                                              Color(red: 0.72, green: 0.48, blue: 1), pink], startPoint: .leading, endPoint: .trailing)
private let sky = LinearGradient(colors: [Color(red: 7 / 255, green: 4 / 255, blue: 15 / 255), Color(red: 42 / 255, green: 12 / 255, blue: 62 / 255)],
                                 startPoint: .top, endPoint: .bottom)

struct GlanceEntry: TimelineEntry {
    let date: Date
    let glance: Glance?
}

struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry {
        GlanceEntry(date: Date(), glance: Glance(song: "Lucid Dreams", era: "GBGR", playing: true, have: 772, total: 2792,
                                                 heardle: "Got it in 2", wordle: "Not played yet"))
    }
    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : GlanceEntry(date: Date(), glance: Glance.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        // redrawn when the app writes; also after midnight, when today's games start over
        let midnight = Calendar.current.startOfDay(for: Date().addingTimeInterval(86400))
        completion(Timeline(entries: [GlanceEntry(date: Date(), glance: Glance.read())], policy: .after(midnight)))
    }
}

struct GlanceView: View {
    let entry: GlanceEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: Text(entry.glance?.song.map { "♪ \($0)" } ?? "Juice Tracker")
        default: home.containerBackground(for: .widget) { sky }
        }
    }

    private var games: (String, String)? {
        guard let g = entry.glance, Calendar.current.isDateInToday(g.at) else { return nil }
        return (g.heardle ?? "", g.wordle ?? "")
    }

    private var home: some View {
        let g = entry.glance
        return VStack(alignment: .leading, spacing: 6) {
            Text("JUICE TRACKER").font(.system(size: 10, weight: .heavy, design: .rounded)).foregroundColor(pink)
            if let g, g.total > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(g.have)").font(.system(size: 28, weight: .black, design: .rounded)).foregroundStyle(rainbow)
                    Text("of \(g.total)").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundColor(muted)
                }
            } else {
                Text("Your Juice WRLD music").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundColor(.white)
            }
            if let song = g?.song {
                Label(song, systemImage: g?.playing == true ? "speaker.wave.2.fill" : "pause.fill")
                    .font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundColor(.white).lineLimit(1)
            }
            if family == .systemMedium, let (heardle, wordle) = games {
                HStack(spacing: 14) {
                    game("Heardle", heardle, "heardle")
                    game("Wordle", wordle, "wordle")
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Button(intent: ShuffleAllIntent()) { Image(systemName: "shuffle") }
                Button(intent: TogglePlayIntent()) { Image(systemName: g?.playing == true ? "pause.fill" : "play.fill") }
                Button(intent: NextSongIntent()) { Image(systemName: "forward.fill") }
            }
            .font(.system(size: 14, weight: .bold)).tint(lime)
        }
        .widgetURL(URL(string: "juicetracker://player"))
    }

    private func game(_ name: String, _ status: String, _ link: String) -> some View {
        Link(destination: URL(string: "juicetracker://\(link)")!) {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundColor(lime)
                Text(status).font(.system(size: 11, design: .rounded)).foregroundColor(muted).lineLimit(1)
            }
        }
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let g = entry.glance, g.total > 0 {
                Gauge(value: Double(g.have), in: 0...Double(g.total)) { Text("999") } currentValueLabel: { Text("\(g.have)") }
                    .gaugeStyle(.accessoryCircularCapacity)
            } else {
                Text("999").font(.system(size: 16, weight: .black, design: .rounded))
            }
        }
        .widgetURL(URL(string: "juicetracker://player"))
    }

    private var rectangular: some View {
        let g = entry.glance
        return VStack(alignment: .leading, spacing: 1) {
            Text("Juice Tracker").font(.system(size: 13, weight: .heavy, design: .rounded))
            Text(g?.song ?? "Tap to play").lineLimit(1)
            if let (heardle, _) = games { Text("Heardle: \(heardle)").lineLimit(1).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(URL(string: "juicetracker://player"))
    }
}

struct JuiceTrackerPhoneWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "JuiceTrackerPhone", provider: GlanceProvider()) { GlanceView(entry: $0) }
            .configurationDisplayName("Juice Tracker")
            .description("What's playing, your collection and today's Heardle and Wordle, with shuffle and play buttons.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Party Live Activity

struct PartyLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PartyActivity.self) { context in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(context.attributes.game) on \(context.attributes.tv)").font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundColor(pink)
                    Spacer()
                    if context.state.round > 0 { Text("Round \(context.state.round)").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundColor(muted) }
                }
                Text(context.state.line).font(.system(size: 16, weight: .bold, design: .rounded)).foregroundColor(.white).lineLimit(2)
                HStack {
                    Label("\(context.state.score)", systemImage: "star.fill").foregroundColor(lime)
                    if context.state.rank > 0 { Text("#\(context.state.rank) of \(context.state.players)").foregroundColor(muted) }
                    else { Text("\(context.state.players) playing").foregroundColor(muted) }
                }
                .font(.system(size: 13, weight: .semibold, design: .rounded))
            }
            .padding(14)
            .activityBackgroundTint(Color(red: 24 / 255, green: 8 / 255, blue: 38 / 255))
            .activitySystemActionForegroundColor(lime)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Label("\(context.state.score)", systemImage: "star.fill").foregroundColor(lime) }
                DynamicIslandExpandedRegion(.trailing) { Text(context.state.rank > 0 ? "#\(context.state.rank)" : "–").foregroundColor(pink) }
                DynamicIslandExpandedRegion(.bottom) { Text(context.state.line).font(.system(size: 14, weight: .semibold, design: .rounded)).lineLimit(2) }
            } compactLeading: {
                Image(systemName: "gamecontroller.fill").foregroundColor(pink)
            } compactTrailing: {
                Text("\(context.state.score)").foregroundColor(lime)
            } minimal: {
                Text("\(context.state.score)").foregroundColor(lime)
            }
        }
    }
}

@main
struct PhoneWidgets: WidgetBundle {
    var body: some Widget {
        JuiceTrackerPhoneWidget()
        PartyLiveActivity()
    }
}
