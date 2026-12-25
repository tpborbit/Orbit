import SwiftUI
import WidgetKit
struct TrialEntry: TimelineEntry { let date: Date }
struct TrialProvider: TimelineProvider {
    func placeholder(in context: Context) -> TrialEntry { TrialEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (TrialEntry) -> Void) { completion(TrialEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<TrialEntry>) -> Void) { completion(Timeline(entries: [TrialEntry(date: .now)], policy: .never)) }
}
struct TrialWidget: Widget {
    var body: some WidgetConfiguration { StaticConfiguration(kind: "trial", provider: TrialProvider()) { _ in Text("Orbit").containerBackground(.background, for: .widget) } }
}
@main struct OrbitWidgetsBundle: WidgetBundle { var body: some Widget { TrialWidget() } }
