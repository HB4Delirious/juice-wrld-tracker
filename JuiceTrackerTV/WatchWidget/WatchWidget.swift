import SwiftUI
import WidgetKit

// The watch face complication: a "999" that opens Juice Tracker. It shows no data: passing data from the Watch app
// to its complication needs an App Group, which a free developer team can't provision.

struct LaunchEntry: TimelineEntry { let date: Date }

struct LaunchProvider: TimelineProvider {
    func placeholder(in context: Context) -> LaunchEntry { LaunchEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (LaunchEntry) -> Void) { completion(LaunchEntry(date: Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LaunchEntry>) -> Void) {
        completion(Timeline(entries: [LaunchEntry(date: Date())], policy: .never))
    }
}

@main
struct JuiceTrackerComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "JuiceTrackerWatch", provider: LaunchProvider()) { _ in
            ZStack {
                AccessoryWidgetBackground()
                Text("999").font(.system(size: 15, weight: .black, design: .rounded))
                    .foregroundStyle(LinearGradient(colors: [.pink, .purple], startPoint: .top, endPoint: .bottom))
            }
            .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Juice Tracker")
        .description("Opens Juice Tracker.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner])
    }
}
