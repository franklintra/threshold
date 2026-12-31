import SwiftUI
import ThresholdKit
import WidgetKit

@main
struct ThresholdWidgets: WidgetBundle {
    var body: some Widget { PlaceholderWidget() }
}

struct PlaceholderWidget: Widget {
    struct Entry: TimelineEntry { var date: Date }
    struct Provider: TimelineProvider {
        func placeholder(in context: Context) -> Entry { Entry(date: Date()) }
        func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: Date())) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) { completion(Timeline(entries: [Entry(date: Date())], policy: .never)) }
    }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "placeholder", provider: Provider()) { _ in Text(verbatim: "Threshold").containerBackground(Palette.surface, for: .widget) }
    }
}
