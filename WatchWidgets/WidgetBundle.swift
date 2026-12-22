import SwiftUI
import WidgetKit

@main
struct LichtstandWidgetBundle: WidgetBundle {
    var body: some Widget { ProbeWidget() }
}

struct ProbeEntry: TimelineEntry { let date: Date }

struct ProbeProvider: TimelineProvider {
    func placeholder(in context: Context) -> ProbeEntry { .init(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (ProbeEntry) -> Void) { completion(.init(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ProbeEntry>) -> Void) {
        completion(Timeline(entries: [.init(date: .now)], policy: .never))
    }
}

struct ProbeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "probe", provider: ProbeProvider()) { _ in Text("L").containerBackground(.black, for: .widget) }
    }
}
