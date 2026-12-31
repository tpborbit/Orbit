#if !targetEnvironment(macCatalyst)
#if ORBIT_WIDGETS
import SwiftUI
import WidgetKit

@available(iOS 17.0, *)
struct OWEntry: TimelineEntry {
    let date: Date
    let m: OWMoment
}

/// draws ahead: when a class starts or ends, at midnight (two nights), and each minute of a running timer
@available(iOS 17.0, *)
struct OWProvider: TimelineProvider {
    /// the timer's ring moves on each minute
    var ring = false
    func placeholder(in context: Context) -> OWEntry { entry(Date(), OWSample.day()) }
    func getSnapshot(in context: Context, completion: @escaping (OWEntry) -> Void) {
        // the gallery shows an example until Orbit has something of its own
        let mine = OWStore.read()
        completion(entry(Date(), context.isPreview && (mine == nil || mine?.tasks.isEmpty == true && mine?.docs.isEmpty == true) ? OWSample.day() : mine))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<OWEntry>) -> Void) {
        let now = Date()
        let s = OWStore.read()
        let start = Calendar.current.startOfDay(for: now)
        var times: Set<Date> = [now, OWDay.add(1, start), OWDay.add(2, start)]
        if let s = s {
            for e in s.events { for d in [e.from, e.to] where d > now && d < OWDay.add(3, start) { times.insert(d) } }
            if s.focus.status == "running" {
                let end = Date(timeIntervalSince1970: s.focus.ends / 1000)
                if end > now { times.insert(end) }
                var d = now.addingTimeInterval(60)
                while ring, d < end, times.count < 200 { times.insert(d); d = d.addingTimeInterval(60) }
            }
        }
        let list = times.sorted().prefix(220).map { entry($0, s) }
        completion(Timeline(entries: Array(list), policy: .after(OWDay.add(1, start).addingTimeInterval(60))))
    }
    private func entry(_ d: Date, _ s: OWSnapshot?) -> OWEntry { OWEntry(date: d, m: OWMoment(date: d, snapshot: s, picked: OWStore.picked)) }
}

@available(iOS 17.0, *)
struct OWHost<Content: View>: View {
    let entry: OWEntry
    let open: String
    @ViewBuilder let content: (OWTheme, OWSize, WidgetFamily) -> Content
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        let t = OWTheme(look: entry.m.s.look, dark: scheme == .dark || entry.m.s.look.night, full: mode == .fullColor)
        let lock = [.accessoryCircular, .accessoryInline, .accessoryRectangular].contains(family)
        Group {
            if entry.m.empty, !lock {
                OWPage(t: t, tab: .today, name: "Samut") {
                    VStack(alignment: .leading) { Spacer(minLength: 0); OWQuiet(t: t, title: "Open Samut", text: "Open it once and this widget fills in."); Spacer(minLength: 0) }
                }
            } else if entry.m.s.small == true, !(open == "today" && family == .systemSmall) {
                if lock { Image(systemName: "lock") } else {
                    OWPage(t: t, tab: .today, name: "Samut") {
                        VStack(alignment: .leading) { Spacer(minLength: 0); OWQuiet(t: t, title: "Comes with a plan", text: "The small Today widget is free."); Spacer(minLength: 0) }
                    }
                }
            } else {
                content(t, family == .systemSmall ? .small : family == .systemMedium ? .medium : family == .systemExtraLarge ? .wide : .large, family)
            }
        }
        .containerBackground(for: .widget) { if lock { Color.clear } else { t.bg } }
        .widgetURL(OWLink.to(open))
    }
}

@available(iOS 17.0, *)
struct OrbitTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OrbitToday", provider: OWProvider()) { e in
            OWHost(entry: e, open: "today") { t, size, family in
                if family == .accessoryInline || family == .accessoryRectangular { OWTodayLock(m: e.m, line: family == .accessoryInline) } else { OWToday(m: e.m, t: t, size: size) }
            }
        }
        .configurationDisplayName("Today").description("Your plan, your next class and the days to your exam.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge, .accessoryRectangular, .accessoryInline])
        .contentMarginsDisabled()
    }
}

@available(iOS 17.0, *)
struct OrbitPlanWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OrbitPlan", provider: OWProvider()) { e in OWHost(entry: e, open: "tasks") { t, size, _ in OWPlan(m: e.m, t: t, size: size) } }
            .configurationDisplayName("Plan").description("Today’s tasks. Tick them off right here.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}

@available(iOS 17.0, *)
struct OrbitExamWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OrbitExam", provider: OWProvider()) { e in
            OWHost(entry: e, open: e.m.s.exams(e.date).isEmpty ? "addexam" : "exam") { t, size, family in
                if family == .accessoryCircular { OWExamLock(m: e.m, kind: .round) }
                else if family == .accessoryInline { OWExamLock(m: e.m, kind: .line) }
                else if family == .accessoryRectangular { OWExamLock(m: e.m, kind: .box) }
                else { OWExamView(m: e.m, t: t, size: size) }
            }
        }
        .configurationDisplayName("Exam").description("Days left, your study plan and the exams after it.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryInline, .accessoryRectangular])
        .contentMarginsDisabled()
    }
}

@available(iOS 17.0, *)
struct OrbitCardsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OrbitCards", provider: OWProvider()) { e in
            OWHost(entry: e, open: "cards") { t, size, family in
                if family == .accessoryCircular { OWCardsLock(m: e.m) } else { OWCards(m: e.m, t: t, size: size) }
            }
        }
        .configurationDisplayName("Flash cards").description("Cards to study today, and the days ahead.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular])
        .contentMarginsDisabled()
    }
}

@available(iOS 17.0, *)
struct OrbitContinueWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OrbitContinue", provider: OWProvider()) { e in
            OWHost(entry: e, open: "last") { t, size, _ in OWContinue(m: e.m, t: t, size: size) }
        }
        .configurationDisplayName("Continue").description("Back to the page you were on. Locked notebooks never show.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

@available(iOS 17.0, *)
struct OrbitFocusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OrbitFocus", provider: OWProvider(ring: true)) { e in
            OWHost(entry: e, open: "focus") { t, size, family in
                if family == .accessoryCircular { OWFocusLock(m: e.m) } else { OWFocusView(m: e.m, t: t, size: size) }
            }
        }
        .configurationDisplayName("Focus").description("Start, pause and finish the timer without opening Samut.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular])
        .contentMarginsDisabled()
    }
}

@available(iOS 17.0, *)
struct OrbitWeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OrbitWeek", provider: OWProvider()) { e in OWHost(entry: e, open: "week") { t, size, _ in OWWeek(m: e.m, t: t, size: size) } }
            .configurationDisplayName("Week").description("How long you focused this week, and your streak.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}
#endif
#endif
