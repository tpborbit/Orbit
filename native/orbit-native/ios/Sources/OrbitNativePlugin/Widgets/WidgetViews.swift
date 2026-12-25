#if !targetEnvironment(macCatalyst)
import SwiftUI
import WidgetKit

/// what a widget is drawn from: the snapshot as it is at that moment
@available(iOS 17.0, *)
struct OWMoment {
    var date = Date()
    var s = OWSnapshot()
    /// nothing written yet: Orbit has to be opened once
    var empty = false
    var length = 25
    init(date: Date, snapshot: OWSnapshot?, picked: Int? = nil) {
        self.date = date
        s = snapshot ?? OWSnapshot()
        empty = snapshot == nil
        s.settle(date.timeIntervalSince1970 * 1000)
        let mine = s.focus.minutes
        let all = OWStore.lengths(mine)
        length = picked.map { all.contains($0) ? $0 : mine } ?? mine
    }
    var ms: Double { date.timeIntervalSince1970 * 1000 }
    func days(_ e: OWExam) -> Int { OWDay.between(OWDay.key(date), e.due) }
}

func owPlural(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")" }

// MARK: small pieces

@available(iOS 17.0, *)
struct OWTaskRow: View {
    let t: OWTheme
    let x: OWTask
    var note = ""
    var body: some View {
        HStack(spacing: 10) {
            OWPressable(press: .tick(x.id, !x.done)) {
                ZStack {
                    if x.done {
                        Circle().fill(t.full ? t.accent : Color.primary.opacity(0.25)).widgetAccentable()
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(t.full ? t.onAccent : Color.primary)
                    } else {
                        Circle().strokeBorder(t.sub, lineWidth: 1.6)
                    }
                }
                .frame(width: 20, height: 20)
                .padding(.vertical, 6).padding(.trailing, 4)
                .contentShape(Rectangle())
            }
            .padding(.trailing, -4)
            .accessibilityLabel(x.done ? "\(x.title), done" : x.title)
            VStack(alignment: .leading, spacing: 0) {
                Text(x.title).font(.system(size: 14, weight: x.done ? .medium : .semibold)).strikethrough(x.done).foregroundStyle(x.done ? t.sub : t.ink)
                if !note.isEmpty { Text(note).font(.system(size: 11)).foregroundStyle(t.sub) }
            }
            .lineLimit(1)
        }
    }
}

@available(iOS 17.0, *)
struct OWEventRow: View {
    let t: OWTheme
    let e: OWEvent
    var narrow = false
    private var detail: String {
        let m = (e.end - e.start) / 60_000
        let long = m <= 0 ? "" : m.truncatingRemainder(dividingBy: 60) == 0 ? "\(Int(m / 60)) h" : OWDay.minutes(m)
        return [narrow ? OWDay.time(e.from) : "", e.place, narrow ? "" : long].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    var body: some View {
        HStack(spacing: 9) {
            if !narrow { Text(OWDay.time(e.from)).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(t.sub).fixedSize() }
            Capsule().fill(t.full ? Color(ow: e.color.hasPrefix("#") ? e.color : "#8e8e93") : Color.primary).frame(width: 3, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(e.title).font(.system(size: 14, weight: .semibold))
                if !detail.isEmpty { Text(detail).font(.system(size: 11)).foregroundStyle(t.sub) }
            }
            .lineLimit(1)
        }
    }
}

@available(iOS 17.0, *)
struct OWThumb: View {
    let t: OWTheme
    let d: OWDoc
    let w: CGFloat, h: CGFloat
    var body: some View {
        ZStack {
            if !d.thumb.isEmpty, let i = OWStore.get("thumb/" + d.thumb).flatMap({ UIImage(data: $0) }) {
                picture(Image(uiImage: i)).scaledToFill()
            } else {
                Color.white
                VStack(spacing: h / 12) { ForEach(0..<8, id: \.self) { _ in Rectangle().fill(Color(ow: "#d5dbe3")).frame(height: 1) } }.padding(w / 9)
            }
        }
        .frame(width: w, height: h)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(t.line, lineWidth: 1))
        .accessibilityHidden(true)
    }
    /// a page keeps its own colours on a tinted Home Screen
    @ViewBuilder private func picture(_ i: Image) -> some View {
        if #available(iOS 18.0, *) { i.resizable().widgetAccentedRenderingMode(.fullColor) } else { i.resizable() }
    }
}

@available(iOS 17.0, *)
struct OWPill: View {
    let t: OWTheme
    let m: OWMoment
    let e: OWExam
    var body: some View {
        let n = m.days(e)
        HStack(spacing: 4) {
            Text(e.title).lineLimit(1).truncationMode(.tail)
            Text(n == 0 ? "today" : n == 1 ? "tomorrow" : "in \(n) days").fixedSize()
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(t.roseInk)
        .padding(.horizontal, 11).padding(.vertical, 6)
        .background(Capsule().fill(t.rose))
    }
}

@available(iOS 17.0, *)
struct OWQuiet: View {
    let t: OWTheme
    let title: String
    var text = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(t.title(22)).lineLimit(1).minimumScaleFactor(0.7)
            if !text.isEmpty { Text(text).font(.system(size: 12)).foregroundStyle(t.sub).lineLimit(3) }
        }
    }
}

@available(iOS 17.0, *)
struct OWBars: View {
    let t: OWTheme
    let values: [Double]
    let labels: [String]
    let mark: Int
    var numbers = false
    var body: some View {
        let top = max(1, values.max() ?? 1)
        GeometryReader { g in
            let gap = min(18, g.size.width / CGFloat(max(1, values.count)) * 0.36)
            HStack(alignment: .bottom, spacing: gap) {
                ForEach(values.indices, id: \.self) { i in
                    VStack(spacing: 4) {
                        Spacer(minLength: 0)
                        if numbers { Text("\(Int(values[i]))").font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(t.sub).lineLimit(1).fixedSize() }
                        UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4, style: .continuous)
                            .fill(i == mark ? t.accent : t.line)
                            .frame(height: max(2, (g.size.height - (numbers ? 34 : 18)) * CGFloat(values[i] / top)))
                            .widgetAccentable(i == mark)
                        Text(labels.indices.contains(i) ? labels[i] : "").font(.system(size: 10)).foregroundStyle(t.sub).fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// the clock: counts by itself while the timer runs
@available(iOS 17.0, *)
struct OWClock: View {
    let m: OWMoment
    let size: CGFloat
    var body: some View {
        let f = m.s.focus
        Group {
            if f.status == "running" {
                let from = Date(timeIntervalSince1970: (f.since - f.before) / 1000)
                Text(timerInterval: from...Date(timeIntervalSince1970: f.ends / 1000), countsDown: !f.noLimit)
            } else {
                let sec = f.status == "idle" ? Double(m.length * 60) : (f.noLimit ? f.before : f.left(m.ms)) / 1000
                Text(sec >= 3600 ? String(format: "%d:%02d:%02d", Int(sec) / 3600, Int(sec) / 60 % 60, Int(sec) % 60) : String(format: "%d:%02d", Int(sec) / 60, Int(sec) % 60))
            }
        }
        .font(.system(size: size, weight: .bold)).monospacedDigit()
        .multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.5)
    }
}

@available(iOS 17.0, *)
struct OWFocusRing: View {
    let t: OWTheme
    let m: OWMoment
    let side: CGFloat
    var body: some View {
        let f = m.s.focus
        OWRing(t: t, part: f.status == "idle" ? 0 : f.noLimit ? min(0.95, f.elapsed(m.ms) / 7_200_000) : min(1, f.elapsed(m.ms) / max(1, f.planned)), width: side > 120 ? 11 : 7) {
            VStack(spacing: 1) {
                OWClock(m: m, size: side > 120 ? side * 0.21 : side * 0.24)
                if side > 90, f.status != "idle" { Text(f.mode != "focus" ? "Break" : f.note.isEmpty ? (f.status == "paused" ? "Paused" : "Focus") : f.note).font(.system(size: 11)).foregroundStyle(t.sub).lineLimit(1) }
            }
            .frame(width: side * 0.7)
        }
        .frame(width: side, height: side)
    }
}

/// Start, Pause or Resume: the one main button
@available(iOS 17.0, *)
struct OWFocusMain: View {
    let t: OWTheme
    let m: OWMoment
    var body: some View {
        let f = m.s.focus
        if f.focusing {
            OWPressable(press: .focus(f.status == "running" ? "pause" : "resume", m.length)) {
                OWButtonLook(t: t, text: f.status == "running" ? "Pause" : "Resume", symbol: f.status == "running" ? "pause.fill" : "play.fill", quiet: f.status == "running")
            }
        } else {
            OWPressable(press: .focus("start", m.length)) { OWButtonLook(t: t, text: "Start focus", symbol: "play.fill") }
        }
    }
}

// MARK: Today

@available(iOS 17.0, *)
struct OWToday: View {
    let m: OWMoment
    let t: OWTheme
    let size: OWSize

    private var plan: [OWTask] { m.s.plan(m.date) }
    private var left: Int { plan.filter { !$0.done }.count }
    private var count: String { plan.isEmpty ? "" : "\(plan.count - left) / \(plan.count)" }
    private var next: [OWEvent] { m.s.next(m.date) }

    var body: some View {
        switch size {
        case .small: small
        case .medium: medium
        case .large: page { VStack(spacing: 0) { planPart; nextPart.padding(.top, 8) } }
        case .wide: wide
        }
    }

    private var small: some View {
        OWPage(t: t, tab: .today, name: "Today") {
            VStack(alignment: .leading, spacing: 0) {
                Text(left == 0 ? (plan.isEmpty ? "Free day" : "All done") : owPlural(left, "task") + " left").font(t.title(22)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                if let e = next.first {
                    Text([OWDay.time(e.from), e.place].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(t.sub).lineLimit(1)
                    Text(e.title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                } else if let x = plan.first(where: { !$0.done }) {
                    Text("Next").font(.system(size: 12)).foregroundStyle(t.sub)
                    Text(x.title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                } else {
                    Text("Nothing more today").font(.system(size: 12)).foregroundStyle(t.sub)
                }
                if let e = m.s.exams(m.date).first {
                    Text("\(e.title) \(m.days(e) == 0 ? "today" : m.days(e) == 1 ? "tomorrow" : "in \(m.days(e))d")").font(.system(size: 11, weight: .semibold)).foregroundStyle(t.roseInk).lineLimit(1).padding(.top, 5)
                }
            }
        }
    }

    private var medium: some View {
        OWPage(t: t, tab: .today, name: "Today") {
            HStack(alignment: .top, spacing: 18) {
                planPart
                VStack(alignment: .leading, spacing: 0) {
                    OWHead(t: t, left: "Next")
                    VStack(alignment: .leading, spacing: 0) {
                        if let e = next.first { OWEventRow(t: t, e: e, narrow: true).padding(.top, 8) }
                        else { Text("No more classes today").font(.system(size: 12)).foregroundStyle(t.sub).padding(.top, 9) }
                    }
                    Spacer(minLength: 4)
                    if let e = m.s.exams(m.date).first { OWPill(t: t, m: m, e: e) }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func page<C: View>(@ViewBuilder _ content: @escaping () -> C) -> some View {
        OWPage(t: t, tab: .today, name: "Today") {
            VStack(alignment: .leading, spacing: 9) { header; content() }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 1) {
                Text(OWDay.text(m.date, "EEEE d MMMM").uppercased()).font(.system(size: 10, weight: .semibold)).kerning(0.9).foregroundStyle(t.sub).lineLimit(1)
                Text("Today").font(t.title(32)).lineLimit(1)
            }
            .fixedSize()
            Spacer(minLength: 8).layoutPriority(-1)
            if let e = m.s.exams(m.date).first { Link(destination: OWLink.to("exam")) { OWPill(t: t, m: m, e: e) }.layoutPriority(1) }
        }
    }

    private var planPart: some View {
        VStack(alignment: .leading, spacing: 3) {
            OWHead(t: t, left: "Plan", right: count)
            if plan.isEmpty {
                Text("Nothing due today").font(.system(size: 12)).foregroundStyle(t.sub).padding(.top, 6)
                Spacer(minLength: 0)
            } else {
                OWRows(items: plan, height: 34) { OWTaskRow(t: t, x: $0, note: late($0)) }
            }
        }
        .frame(maxWidth: .infinity)
    }
    private func late(_ x: OWTask) -> String {
        if x.done || size == .small || size == .medium { return "" }
        if !x.due.isEmpty, x.due < OWDay.key(m.date) { return "Late" }
        return x.time
    }

    private var nextPart: some View {
        VStack(alignment: .leading, spacing: 4) {
            if next.isEmpty, let e = m.s.firstTomorrow(m.date) {
                OWHead(t: t, left: "Tomorrow")
                OWEventRow(t: t, e: e).padding(.top, 5)
            } else {
                OWHead(t: t, left: size == .wide ? "Schedule" : "Next", right: m.s.allDay(m.date).first?.title ?? "")
                if next.isEmpty { Text("No more classes or events today").font(.system(size: 12)).foregroundStyle(t.sub).padding(.top, 6) }
                ForEach(next.prefix(2)) { OWEventRow(t: t, e: $0).padding(.top, 5) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var wide: some View {
        OWPage(t: t, tab: .today, name: "Today") {
            HStack(alignment: .top, spacing: 30) {
                VStack(alignment: .leading, spacing: 9) { header; planPart }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 0) {
                    nextPart
                    if let d = m.s.docs.first {
                        OWHead(t: t, left: "Continue").padding(.top, 16)
                        Link(destination: OWLink.to("doc", d.id)) {
                            HStack(alignment: .top, spacing: 11) {
                                OWThumb(t: t, d: d, w: 48, h: 62)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(d.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(t.ink).lineLimit(2)
                                    Text("Page \(d.page) of \(d.pages)").font(.system(size: 12)).foregroundStyle(t.sub)
                                }.padding(.top, 4)
                                Spacer(minLength: 0)
                            }
                        }.padding(.top, 8)
                    }
                    Spacer(minLength: 6)
                    HStack(spacing: 10) {
                        OWFocusMain(t: t, m: m)
                        if m.s.hasCards {
                            Link(destination: OWLink.to("cards")) { OWButtonLook(t: t, text: m.s.cardsDue(m.date) == 0 ? "Cards done" : owPlural(m.s.cardsDue(m.date), "card"), quiet: true) }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: Plan

@available(iOS 17.0, *)
struct OWPlan: View {
    let m: OWMoment
    let t: OWTheme
    let size: OWSize
    var body: some View {
        let plan = m.s.plan(m.date)
        let left = plan.filter { !$0.done }.count
        OWPage(t: t, tab: .tasks, name: "Tasks") {
            if left == 0, size != .large || plan.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 0)
                    OWQuiet(t: t, title: plan.isEmpty ? "Nothing due" : "All done", text: m.s.later(m.date).map { "Next: \($0.title)" } ?? (plan.isEmpty ? "Enjoy the free time." : "Your plan is finished."))
                    Spacer(minLength: 0)
                    if size == .large { add }
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    OWHead(t: t, left: size == .small ? "Plan" : "Today’s plan", right: "\(plan.count - left) / \(plan.count)")
                    OWRows(items: plan, height: size == .large ? 36 : 34) { x in
                        OWTaskRow(t: t, x: x, note: size != .large || x.done ? "" : x.due < OWDay.key(m.date) && !x.due.isEmpty ? "Late" : x.time)
                    }
                    if size == .large { add }
                }
            }
        }
    }
    private var add: some View {
        Link(destination: OWLink.to("addtask")) {
            Label("Add a task", systemImage: "plus").font(.system(size: 13, weight: .semibold)).foregroundStyle(t.accent).frame(height: 26)
        }
    }
}

// MARK: Exam

@available(iOS 17.0, *)
struct OWExamView: View {
    let m: OWMoment
    let t: OWTheme
    let size: OWSize
    var body: some View {
        let all = m.s.exams(m.date)
        OWPage(t: t, tab: .exam, name: "Exam") {
            if let e = all.first {
                switch size {
                case .small: VStack(alignment: .leading, spacing: 0) { Spacer(minLength: 0); count(e) }
                case .medium:
                    HStack(alignment: .top, spacing: 20) {
                        VStack(alignment: .leading, spacing: 0) { Spacer(minLength: 0); count(e) }.frame(maxWidth: .infinity, alignment: .leading)
                        study(e).frame(maxWidth: .infinity)
                    }
                default: large(e, Array(all.dropFirst()))
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 0)
                    OWQuiet(t: t, title: "No exam set", text: "Add one and see the days count down here.")
                    Spacer(minLength: 0)
                    if size == .small { OWButtonLook(t: t, text: "Add exam", quiet: true) }
                    else { Link(destination: OWLink.to("addexam")) { OWButtonLook(t: t, text: "Add exam", quiet: true) } }
                }
            }
        }
    }
    private func when(_ e: OWExam) -> String {
        [OWDay.date(e.due).map { OWDay.text($0, "EEE d MMM") } ?? e.due, e.time].filter { !$0.isEmpty }.joined(separator: " · ")
    }
    private func count(_ e: OWExam) -> some View {
        let n = m.days(e)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                if n == 0 { Text("Today").font(.system(size: 34, weight: .bold)) }
                else {
                    Text("\(n)").font(.system(size: 44, weight: .bold)).monospacedDigit().widgetAccentable()
                    Text(n == 1 ? "day" : "days").font(.system(size: 17, weight: .semibold))
                }
            }
            Text(e.title).font(.system(size: 14, weight: .semibold)).lineLimit(size == .small ? 2 : 1).padding(.top, 4)
            Text(when(e)).font(.system(size: 12)).foregroundStyle(t.sub).lineLimit(1)
        }
    }
    private func study(_ e: OWExam) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if e.planned > 0 {
                OWHead(t: t, left: "Study plan", right: "\(e.studied) / \(e.planned)")
                ProgressLine(t: t, part: Double(e.studied) / Double(e.planned)).padding(.top, 7)
                OWRows(items: m.s.study(e, m.date), height: 32) { OWTaskRow(t: t, x: $0) }.padding(.top, 4)
            } else {
                OWHead(t: t, left: "Study plan")
                Text("Choose what it covers, and Orbit spreads it over the days left.").font(.system(size: 12)).foregroundStyle(t.sub).padding(.top, 6)
                Spacer(minLength: 4)
                Link(destination: OWLink.to("planexam", e.id)) { OWButtonLook(t: t, text: "Plan study", quiet: true) }
            }
        }
    }
    private func large(_ e: OWExam, _ rest: [OWExam]) -> some View {
        GeometryReader { g in large(e, rest, low: g.size.height < 285) }
    }
    private func large(_ e: OWExam, _ rest: [OWExam], low: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                count(e)
                Spacer(minLength: 8)
                if e.planned > 0 {
                    OWRing(t: t, part: Double(e.studied) / Double(e.planned)) {
                        VStack(spacing: 0) {
                            Text("\(e.studied)/\(e.planned)").font(.system(size: 18, weight: .bold)).monospacedDigit()
                            Text("studied").font(.system(size: 10)).foregroundStyle(t.sub)
                        }
                    }.frame(width: 84, height: 84)
                }
            }
            if e.planned > 0 {
                OWHead(t: t, left: "To study").padding(.top, 12)
                OWRows(items: m.s.study(e, m.date), height: 34) { OWTaskRow(t: t, x: $0) }.padding(.top, 2)
            } else { study(e).padding(.top, 12) }
            if !rest.isEmpty {
                OWHead(t: t, left: "After that").padding(.top, 6)
                ForEach(rest.prefix(low ? 1 : 2)) { x in
                    HStack {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(x.title).font(.system(size: 14, weight: .semibold))
                            Text(when(x)).font(.system(size: 11)).foregroundStyle(t.sub)
                        }.lineLimit(1)
                        Spacer(minLength: 8)
                        Text(owPlural(m.days(x), "day")).font(.system(size: 14, weight: .semibold)).monospacedDigit().fixedSize()
                    }.frame(height: 38).padding(.top, 2)
                }
            }
        }
    }
}

@available(iOS 17.0, *)
struct ProgressLine: View {
    let t: OWTheme
    let part: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(t.soft)
                Capsule().fill(t.accent).frame(width: g.size.width * CGFloat(max(0, min(1, part)))).widgetAccentable()
            }
        }.frame(height: 6)
    }
}

// MARK: Flash cards

@available(iOS 17.0, *)
struct OWCards: View {
    let m: OWMoment
    let t: OWTheme
    let size: OWSize
    private var due: Int { m.s.cardsDue(m.date) }
    private var part: Double { let d = m.s.cardsDone(m.date); return d + due == 0 ? 0 : Double(d) / Double(d + due) }
    /// decks are counted for the snapshot's day
    private var decks: [OWDeck] { OWDay.key(m.date) == m.s.day ? m.s.decks.filter { $0.due > 0 } : [] }
    var body: some View {
        OWPage(t: t, tab: .cards, name: "Cards") {
            if !m.s.hasCards {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 0)
                    OWQuiet(t: t, title: "No cards yet", text: "Make a deck in Orbit, or bring one from Anki.")
                    Spacer(minLength: 0)
                }
            } else {
                switch size {
                case .small: left(ring: true)
                case .medium:
                    HStack(alignment: .top, spacing: 20) {
                        left(ring: false).frame(width: 128)
                        VStack(alignment: .leading, spacing: 3) {
                            if decks.isEmpty { ahead } else {
                                OWHead(t: t, left: "Decks")
                                OWRows(items: decks, height: 30) { deck($0) }
                            }
                        }
                    }
                default:
                    GeometryReader { g in
                    let low = g.size.height < 285
                    VStack(alignment: .leading, spacing: 0) {
                        HStack { number; Spacer(); circle(low ? 58 : 70) }
                        if !decks.isEmpty {
                            OWHead(t: t, left: "Decks").padding(.top, 10)
                            OWRows(items: decks, height: 31) { deck($0) }.padding(.top, 2)
                        }
                        ahead.frame(height: low && !decks.isEmpty ? 74 : 104).padding(.top, 6)
                        if decks.isEmpty { Spacer(minLength: 0) }
                        study.padding(.top, low ? 7 : 11)
                    }
                    }
                }
            }
        }
    }
    private var number: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: "\(due)").font(.system(size: 44, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).widgetAccentable()
            Text(due == 0 ? "All caught up" : due == 1 ? "card today" : "cards today").font(.system(size: 12)).foregroundStyle(t.sub).lineLimit(1)
        }
    }
    private func circle(_ side: CGFloat) -> some View {
        OWRing(t: t, part: due == 0 ? 1 : part, width: side > 60 ? 8 : 6) {
            if due == 0 { Image(systemName: "checkmark").font(.system(size: side * 0.28, weight: .bold)) }
            else { Text("\(Int((part * 100).rounded()))%").font(.system(size: side * 0.21, weight: .bold)).monospacedDigit() }
        }.frame(width: side, height: side)
    }
    private func left(ring: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 0)
            HStack(alignment: .center) { number; if ring, due < 100 { Spacer(minLength: 4); circle(50) } }
            Spacer(minLength: 4)
            if size == .small { look } else { study }
        }
    }
    private var look: some View { OWButtonLook(t: t, text: due == 0 ? "Open cards" : "Study now", symbol: due == 0 ? "" : "play.fill", quiet: due == 0) }
    private var study: some View { Link(destination: OWLink.to("cards")) { look } }
    private func deck(_ d: OWDeck) -> some View {
        HStack { Text(d.name).font(.system(size: 14, weight: .semibold)).lineLimit(1); Spacer(minLength: 8); Text("\(d.due)").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(t.sub) }
    }
    private var ahead: some View {
        let v = m.s.cardsAhead(m.date)
        return VStack(alignment: .leading, spacing: 7) {
            OWHead(t: t, left: "Next \(max(1, v.count)) days")
            OWBars(t: t, values: v.map(Double.init), labels: v.indices.map { OWDay.text(OWDay.add($0, m.date), "EEEEE") }, mark: 0, numbers: true)
        }
    }
}

// MARK: Continue

@available(iOS 17.0, *)
struct OWContinue: View {
    let m: OWMoment
    let t: OWTheme
    let size: OWSize
    var body: some View {
        OWPage(t: t, tab: .plain, name: "Notebooks") {
            if let d = m.s.docs.first {
                switch size {
                case .small:
                    VStack(alignment: .leading, spacing: 0) {
                        GeometryReader { g in OWThumb(t: t, d: d, w: g.size.height * 0.77, h: g.size.height) }
                        Text(d.title).font(.system(size: 14, weight: .semibold)).lineLimit(1).padding(.top, 7)
                        Text("Page \(d.page) of \(d.pages)").font(.system(size: 12)).foregroundStyle(t.sub)
                    }
                case .medium:
                    VStack(alignment: .leading, spacing: 8) {
                        head
                        GeometryReader { g in
                            let h = g.size.height
                            HStack(alignment: .top, spacing: 10) {
                                Link(destination: OWLink.to("doc", d.id)) {
                                    HStack(alignment: .top, spacing: 11) {
                                        OWThumb(t: t, d: d, w: h * 0.77, h: h)
                                        words(d).padding(.top, 3).frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                ForEach(m.s.docs.dropFirst().prefix(2)) { x in Link(destination: OWLink.to("doc", x.id)) { OWThumb(t: t, d: x, w: h * 0.54, h: h * 0.7) }.accessibilityLabel(x.title) }
                            }
                        }
                    }
                default:
                    VStack(alignment: .leading, spacing: 0) {
                        head
                        Link(destination: OWLink.to("doc", d.id)) {
                            HStack(alignment: .top, spacing: 14) {
                                OWThumb(t: t, d: d, w: 92, h: 120)
                                VStack(alignment: .leading, spacing: 14) { words(d); OWButtonLook(t: t, text: "Open page").frame(width: 120) }.padding(.top, 5)
                                Spacer(minLength: 0)
                            }
                        }.padding(.top, 9)
                        if m.s.docs.count > 1 {
                            OWHead(t: t, left: "Recent").padding(.top, 15)
                            HStack(alignment: .top, spacing: 14) {
                                ForEach(m.s.docs.dropFirst().prefix(3)) { x in
                                    Link(destination: OWLink.to("doc", x.id)) {
                                        VStack(alignment: .leading, spacing: 5) {
                                            GeometryReader { g in OWThumb(t: t, d: x, w: min(g.size.width, g.size.height * 0.77), h: min(g.size.height, g.size.width / 0.77)) }
                                            Text(x.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(t.ink).lineLimit(1)
                                        }.frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                if m.s.docs.count < 4 { ForEach(0..<(4 - m.s.docs.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity) } }
                            }.padding(.top, 9)
                        } else { Spacer(minLength: 0) }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 0)
                    OWQuiet(t: t, title: "No notebooks yet", text: "Open Orbit to make one or bring in a PDF.")
                    Spacer(minLength: 0)
                }
            }
        }
    }
    private var head: some View {
        HStack(spacing: 0) {
            OWHead(t: t, left: "Continue")
        }
        .overlay(alignment: .topTrailing) {
            Link(destination: OWLink.to("quicknote")) {
                Text("QUICK NOTE +").font(.system(size: 10, weight: .bold)).kerning(0.9).foregroundStyle(t.accent).padding(.leading, 20).padding(.bottom, 8).contentShape(Rectangle())
            }
        }
    }
    private func words(_ d: OWDoc) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(d.title).font(.system(size: size == .large ? 16 : 14, weight: .semibold)).foregroundStyle(t.ink).lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.leading)
            Text(verbatim: "Page \(d.page) of \(d.pages)").font(.system(size: 12)).foregroundStyle(t.sub).lineLimit(1).minimumScaleFactor(0.8)
            if let e = edited(d) { Text(e).font(.system(size: 12)).foregroundStyle(t.sub).lineLimit(1) }
        }
    }
    private func edited(_ d: OWDoc) -> String? {
        guard let x = OWContinue.iso.date(from: d.updated) else { return nil }
        let n = OWDay.between(OWDay.key(x), OWDay.key(m.date))
        return n <= 0 ? "Edited \(OWDay.time(x))" : n == 1 ? "Edited yesterday" : "Edited \(OWDay.text(x, "d MMM"))"
    }
    private static let iso: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
}

// MARK: Focus

@available(iOS 17.0, *)
struct OWFocusView: View {
    let m: OWMoment
    let t: OWTheme
    let size: OWSize
    private var today: [OWSession] { let k = OWDay.key(m.date); return m.s.sessions.filter { $0.day == k }.sorted { $0.start > $1.start } }
    var body: some View {
        let total = OWDay.minutes(m.s.focused(m.date))
        OWPage(t: t, tab: .plain, name: "Focus") {
            switch size {
            case .small:
                VStack(spacing: 6) {
                    GeometryReader { g in OWFocusRing(t: t, m: m, side: min(g.size.width, g.size.height)).frame(maxWidth: .infinity) }
                    OWFocusMain(t: t, m: m)
                }
            case .medium:
                HStack(spacing: 20) {
                    GeometryReader { g in OWFocusRing(t: t, m: m, side: min(g.size.width, g.size.height)).frame(maxHeight: .infinity) }.frame(width: 112)
                    VStack(spacing: 10) { OWHead(t: t, left: "Focus", right: "\(total) today"); controls }.frame(maxHeight: .infinity)
                }
            default:
                GeometryReader { g in
                let low = g.size.height < 285
                VStack(spacing: 0) {
                    OWFocusRing(t: t, m: m, side: low ? 108 : 146).frame(maxWidth: .infinity)
                    controls.padding(.top, low ? 7 : 12)
                    OWHead(t: t, left: "Today", right: total).padding(.top, low ? 9 : 14)
                    if today.isEmpty {
                        Text("No sessions yet today").font(.system(size: 12)).foregroundStyle(t.sub).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                        Spacer(minLength: 0)
                    } else {
                        OWRows(items: today, height: 38) { x in
                            HStack {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(x.title).font(.system(size: 14, weight: .semibold))
                                    Text(OWDay.time(Date(timeIntervalSince1970: x.start / 1000))).font(.system(size: 11)).foregroundStyle(t.sub)
                                }.lineLimit(1)
                                Spacer(minLength: 8)
                                Text(OWDay.minutes(x.minutes)).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                            }
                        }
                    }
                }
                }
            }
        }
    }
    /// nothing running: the length and Start; running: Pause and Finish
    @ViewBuilder private var controls: some View {
        if m.s.focus.focusing {
            HStack(spacing: 10) {
                OWFocusMain(t: t, m: m)
                OWPressable(press: .focus("finish", m.length)) { OWButtonLook(t: t, text: "Finish", quiet: true) }
            }
        } else {
            VStack(spacing: 8) {
                HStack(spacing: 7) {
                    ForEach(OWStore.lengths(m.s.focus.minutes), id: \.self) { n in
                        OWPressable(press: .length(n)) {
                            Text("\(n)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(n == m.length ? t.accent : t.sub)
                                .frame(maxWidth: .infinity).frame(height: 29)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(n == m.length ? t.soft : Color.clear))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(n == m.length ? t.accent : t.line, lineWidth: n == m.length ? 1.5 : 1))
                                .contentShape(Rectangle())
                        }.accessibilityLabel("\(n) minutes")
                    }
                }
                OWFocusMain(t: t, m: m)
            }
        }
    }
}

// MARK: Week

@available(iOS 17.0, *)
struct OWWeek: View {
    let m: OWMoment
    let t: OWTheme
    let size: OWSize
    var body: some View {
        let v = m.s.weekMinutes(m.date)
        let total = v.reduce(0, +)
        let run = m.s.streak(m.date)
        let monday = OWDay.monday(m.date)
        let mark = OWDay.between(OWDay.key(monday), OWDay.key(m.date))
        let labels = (0..<7).map { OWDay.text(OWDay.add($0, monday), "EEEEE") }
        OWPage(t: t, tab: .plain, name: "Insights") {
            switch size {
            case .small:
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 0)
                    Text(OWDay.minutes(total)).font(.system(size: 31, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).widgetAccentable()
                    Text("focused this week").font(.system(size: 12)).foregroundStyle(t.sub).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(run == 0 ? "No streak yet" : "\(run)-day streak").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    HStack(spacing: 5) { ForEach(v.indices, id: \.self) { i in Capsule().fill(v[i] > 0 ? t.accent : t.line).frame(height: 7) } }.padding(.top, 7)
                }
            case .medium:
                VStack(alignment: .leading, spacing: 8) {
                    OWHead(t: t, left: "This week", right: run > 0 ? "\(run)-day streak" : "")
                    HStack(alignment: .bottom, spacing: 20) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(OWDay.minutes(total)).font(.system(size: 32, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).widgetAccentable()
                            Text("focused").font(.system(size: 12)).foregroundStyle(t.sub)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        OWBars(t: t, values: v, labels: labels, mark: mark).frame(maxWidth: .infinity)
                    }
                }
            default:
                let more = m.s.moreThanLastWeek(m.date)
                VStack(alignment: .leading, spacing: 0) {
                    OWHead(t: t, left: "This week", right: run > 0 ? "\(run)-day streak" : "")
                    Text(OWDay.minutes(total)).font(.system(size: 42, weight: .bold)).monospacedDigit().lineLimit(1).widgetAccentable().padding(.top, 6)
                    Text(abs(more) < 1 ? "focused" : "focused, \(OWDay.minutes(abs(more))) \(more > 0 ? "more" : "less") than last week by now").font(.system(size: 12)).foregroundStyle(t.sub).lineLimit(1).minimumScaleFactor(0.8)
                    OWBars(t: t, values: v, labels: labels, mark: mark).padding(.top, 10)
                    let list = m.s.subjectsWeek == OWDay.key(monday) ? Array(m.s.subjects.prefix(3)) : []
                    if !list.isEmpty {
                        OWHead(t: t, left: "By subject").padding(.top, 10)
                        ForEach(list) { x in
                            HStack { Text(x.name).lineLimit(1); Spacer(minLength: 8); Text(OWDay.minutes(x.minutes)).monospacedDigit() }.font(.system(size: 14, weight: .semibold)).frame(height: 30)
                        }
                    }
                }
            }
        }
    }
}
#endif
