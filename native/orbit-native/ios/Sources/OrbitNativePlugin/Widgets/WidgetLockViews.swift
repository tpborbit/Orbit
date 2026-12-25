#if !targetEnvironment(macCatalyst)
import SwiftUI
import WidgetKit

/// The Lock Screen's small ones: exam, cards, focus (round), the next class (a line or two), and one line by the date.
@available(iOS 17.0, *)
struct OWRound: View {
    let top: String
    let bottom: String
    var part: Double?
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let p = part { Circle().inset(by: 3).trim(from: 0, to: max(0.001, min(1, p))).stroke(style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90)).widgetAccentable() }
            VStack(spacing: -1) {
                Text(top).font(.system(size: 21, weight: .bold)).monospacedDigit().minimumScaleFactor(0.5)
                Text(bottom).font(.system(size: 10, weight: .semibold)).minimumScaleFactor(0.7)
            }.lineLimit(1).padding(9)
        }
    }
}

@available(iOS 17.0, *)
struct OWExamLock: View {
    let m: OWMoment
    let kind: Kind
    enum Kind { case round, line, box }
    var body: some View {
        let e = m.s.exams(m.date).first
        let n = e.map { m.days($0) } ?? 0
        switch kind {
        case .round: OWRound(top: e == nil ? "–" : "\(n)", bottom: e == nil ? "exam" : n == 1 ? "day" : "days")
        case .line: Text(e.map { "\($0.title) \(n == 0 ? "today" : n == 1 ? "tomorrow" : "in \(n) days")" } ?? "No exam set")
        case .box:
            VStack(alignment: .leading, spacing: 1) {
                Text(e == nil ? "No exam set" : n == 0 ? "Today" : n == 1 ? "Tomorrow" : "In \(n) days").font(.headline).widgetAccentable()
                if let e = e {
                    Text(e.title).font(.subheadline).lineLimit(1)
                    Text(e.planned > 0 ? "\(e.studied) of \(e.planned) studied" : OWDay.date(e.due).map { OWDay.text($0, "EEE d MMM") } ?? "").font(.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

@available(iOS 17.0, *)
struct OWCardsLock: View {
    let m: OWMoment
    var body: some View {
        let due = m.s.cardsDue(m.date), done = m.s.cardsDone(m.date)
        OWRound(top: "\(due)", bottom: due == 1 ? "card" : "cards", part: due + done == 0 ? nil : Double(done) / Double(due + done))
    }
}

@available(iOS 17.0, *)
struct OWTodayLock: View {
    let m: OWMoment
    let line: Bool
    var body: some View {
        let next = m.s.next(m.date)
        let left = m.s.plan(m.date).filter { !$0.done }
        if line {
            Text(next.first.map { "\(OWDay.time($0.from)) \($0.title)" } ?? (left.isEmpty ? "All done today" : owPlural(left.count, "task") + " left"))
        } else {
            VStack(alignment: .leading, spacing: 1) {
                if let e = next.first {
                    Text([OWDay.time(e.from), e.place].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    Text(e.title).font(.headline).widgetAccentable()
                    Text(next.count > 1 ? "then \(next[1].title), \(OWDay.time(next[1].from))" : left.isEmpty ? "Plan finished" : owPlural(left.count, "task") + " left").font(.caption).foregroundStyle(.secondary)
                } else if let x = left.first {
                    Text(owPlural(left.count, "task") + " left").font(.caption).foregroundStyle(.secondary)
                    Text(x.title).font(.headline).widgetAccentable()
                    if left.count > 1 { Text(left[1].title).font(.caption).foregroundStyle(.secondary) }
                } else {
                    Text("All done today").font(.headline)
                    if let e = m.s.firstTomorrow(m.date) { Text("Tomorrow \(OWDay.time(e.from)) \(e.title)").font(.caption).foregroundStyle(.secondary) }
                }
            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

@available(iOS 17.0, *)
struct OWFocusLock: View {
    let m: OWMoment
    var body: some View {
        let f = m.s.focus
        if f.status == "idle" { OWRound(top: "\(Int(m.s.focused(m.date).rounded()))", bottom: "min today") }
        else {
            ZStack {
                AccessoryWidgetBackground()
                Circle().inset(by: 3).trim(from: 0, to: max(0.001, min(1, f.elapsed(m.ms) / max(1, f.planned)))).stroke(style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90)).widgetAccentable()
                VStack(spacing: 0) {
                    OWClock(m: m, size: 15)
                    Text(f.mode == "focus" ? "focus" : "break").font(.system(size: 9, weight: .semibold))
                }.padding(9)
            }
        }
    }
}
#endif
