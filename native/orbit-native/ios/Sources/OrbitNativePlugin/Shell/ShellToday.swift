import UIKit

/// Today: numbers at the top, the day as a timeline, today's plan (add from here), focus, schedule
/// (opens the Planner), Today canvas & notebooks, and the week.
final class ShellToday: ShellPage {
    override func build() -> [UIView] {
        let today = ShellDates.key()
        let by = focusByDay()
        let focusToday = by[today] ?? 0
        let tasks = st.tasks
        let mine = tasks.filter { let d = $0.str("dueDate"); return !d.isEmpty && (d == today || (d < today && $0.str("status") != "done")) || ($0.str("status") == "done" && $0.str("completedAt").hasPrefix(today)) }
            .sorted { ($0.str("status") == "done" ? 1 : 0, $0.str("dueTime")) < ($1.str("status") == "done" ? 1 : 0, $1.str("dueTime")) }
        let doneCount = mine.filter { $0.str("status") == "done" }.count
        let weekStart = ShellDates.startOfWeek(Date())
        let dueWeek = tasks.filter { let d = $0.str("dueDate"); return !d.isEmpty && $0.str("status") != "done" && d >= ShellDates.key(weekStart) && d < ShellDates.key(weekStart.addingTimeInterval(7 * 86400)) }.count
        let overdue = tasks.filter { let d = $0.str("dueDate"); return !d.isEmpty && d < today && $0.str("status") != "done" }.count

        var out: [UIView] = []
        out.append(header(t.paper ? ShellDates.fmt(Date(), "MMMM") : "Today", t.paper ? ShellDates.fmt(Date(), "EEEE · dd · yyyy") : ShellDates.fmt(Date(), "EEEE d MMMM"), buttons: [button("Plan", symbol: "calendar") { [weak self] in self?.root?.go("/planner") }]))
        // A: the numbers
        out.append(row([
            stat("Focused today", ShellDates.minutes(focusToday), action: { [weak self] in self?.root?.go("/analytics") }),
            stat("Today’s plan", "\(doneCount) / \(mine.count)", mine.isEmpty ? "" : "\(Int(Double(doneCount) / Double(max(1, mine.count)) * 100))%", action: { [weak self] in
                guard let tasks = self?.root?.pages["/tasks"] as? ShellTasks else { return }
                tasks.project = ""
                tasks.filter = "today"
                self?.root?.go("/tasks")
            }),
            stat("Study streak", "\(streak()) days", action: { [weak self] in self?.root?.go("/analytics") }),
            stat("Due this week", "\(dueWeek)", overdue > 0 ? "\(overdue) overdue" : "", noteColor: overdue > 0 ? .systemRed : nil, action: { [weak self] in
                guard let tasks = self?.root?.pages["/tasks"] as? ShellTasks else { return }
                tasks.project = ""
                tasks.filter = overdue > 0 ? "overdue" : "upcoming"
                self?.root?.go("/tasks")
            }),
        ], spacing: 12, equal: true))

        // B: the day as a timeline (done focus = solid, planned = dashed, events)
        let tl = ShellTimeline()
        tl.theme = t
        tl.day = Date()
        let d0 = ShellDates.startOfToday
        tl.blocks = st.sessions.filter { $0.str("date") == today && $0.str("mode") == "focus" }.map { (x: [String: Any]) -> ShellTimeline.Block in
            let x0 = x
            return ShellTimeline.Block(start: Date(timeIntervalSince1970: x0.num("startedAt") / 1000), end: Date(timeIntervalSince1970: x0.num("endedAt") / 1000), color: t.accent, dashed: false, title: OrbitShell.state.tasks.first { $0.str("id") == x0.str("taskId") }?.str("title") ?? "Focus")
        }
        let events = ShellEvents.get(from: d0, to: d0.addingTimeInterval(86400)) ?? []
        tl.blocks += events.filter { !$0.bool("allDay") }.map { (e: [String: Any]) -> ShellTimeline.Block in
            ShellTimeline.Block(start: Date(timeIntervalSince1970: e.num("start") / 1000), end: Date(timeIntervalSince1970: e.num("end") / 1000), color: shellColor(e.str("color"), .systemGray), dashed: true, title: e.str("title"))
        }
        tl.blocks += tasks.filter { $0.num("scheduledStart") > 0 && $0.str("status") != "done" && Calendar.current.isDateInToday(Date(timeIntervalSince1970: $0.num("scheduledStart") / 1000)) }.map { (x: [String: Any]) -> ShellTimeline.Block in
            let s = Date(timeIntervalSince1970: x.num("scheduledStart") / 1000)
            return ShellTimeline.Block(start: s, end: s.addingTimeInterval(max(30, x.num("estimate")) * 60), color: t.accentText, dashed: true, title: x.str("title"))
        }
        out.append(card("Your day", action: ("Open in Planner", { [weak self] in self?.root?.go("/planner") }), [sized(tl, h: 64), label("Solid: focus done · dotted: planned and events · tap a block to see what it is", t.font(12), t.text3)]))

        // plan + focus side by side
        var plan: [UIView] = mine.isEmpty ? [empty("Nothing due today. Add something below.")] : mine.prefix(8).map { taskRow($0, showDate: $0.str("dueDate") != today) }
        if mine.count > 8 { plan.append(label("+ \(mine.count - 8) more in Tasks", t.font(13), t.text2)) }
        plan.append(entry("Add to today’s plan…", id: "shell-today-add") { v in OrbitShell.command("addToday", ["title": v]) })
        let planCard = card("Today’s plan", action: ("All tasks", { [weak self] in self?.root?.go("/tasks") }), plan)

        let ring = ShellRing()
        ring.color = t.accent
        ring.track = t.hover
        let planned = max(1, st.focusLink.num("planned"))
        ring.progress = st.focusStatus == "idle" ? 0 : CGFloat(1 - st.focusLeft * 1000 / planned)
        let secs = Int(st.focusStatus == "idle" ? st.focusPrefs.num("focusMin") * 60 : st.focusLeft)
        let time = label(String(format: "%02d:%02d", secs / 60, secs % 60), .monospacedDigitSystemFont(ofSize: 30, weight: .bold), t.text)
        time.textAlignment = .center
        let ringBox = sized(UIView(), w: 150, h: 150)
        ringBox.addSubview(ring)
        ringBox.addSubview(time)
        ring.frame = CGRect(x: 0, y: 0, width: 150, height: 150)
        ring.backgroundColor = .clear
        time.frame = CGRect(x: 0, y: 55, width: 150, height: 40)
        let running = st.focusStatus == "running"
        let main = button(st.focusStatus == "idle" ? "Start focus" : running ? "Pause" : "Resume", symbol: running ? "pause.fill" : "play.fill", primary: true) {
            OrbitShell.command(OrbitShell.state.focusStatus == "idle" ? "focusStart" : OrbitShell.state.focusStatus == "running" ? "focusPause" : "focusResume")
        }
        let focusCard = card("Focus", action: ("Open", { [weak self] in self?.root?.go("/focus") }), [row([spacer(), ringBox, spacer()]), main, label("\(st.sessions.filter { $0.str("date") == today && $0.str("mode") == "focus" }.count) sessions today", t.font(12), t.text2)])
        focusCard.widthAnchor.constraint(equalToConstant: 280).isActive = true
        out.append(row([planCard, focusCard], spacing: 14, align: .top))

        // schedule → planner
        var sched: [UIView] = []
        for e in events.sorted(by: { $0.num("start") < $1.num("start") }).prefix(6) {
            let s = Date(timeIntervalSince1970: e.num("start") / 1000)
            let bar = sized(UIView(), w: 4, h: 30)
            bar.backgroundColor = shellColor(e.str("color"), .systemGray)
            bar.layer.cornerRadius = 2
            let r = row([bar, label(e.str("title"), t.font(14, .medium), t.text), spacer(), label(e.bool("allDay") ? "All day" : ShellDates.fmt(s, "HH:mm"), t.font(12), t.text2)])
            sched.append(ShellTap(r) { [weak self] in self?.root?.go("/planner") })
        }
        if sched.isEmpty { sched.append(empty(ShellEvents.get(from: d0, to: d0.addingTimeInterval(86400)) == nil ? "Loading…" : "No events today.")) }
        let schedCard = card("Schedule", action: ("Planner", { [weak self] in self?.root?.go("/planner") }), sched)

        // Today canvas & notebooks
        let docs = st.docs.filter { !$0.planner }.sorted { $0.updatedAt > $1.updatedAt }.prefix(2)
        var nb: [UIView] = [ShellTap(row([sized(UIImageView(image: UIImage(systemName: "scribble.variable")), w: 28, h: 28), column([label("Today canvas", t.title(15), t.text), label("Infinite notes · \(ShellDates.fmt(Date(), "EEE d MMM"))", t.font(12), t.text2)], spacing: 2), spacer(), label("Open ›", t.font(13, .semibold), t.accentText)])) { OrbitShell.command("todayCanvas") }]
        for d in docs {
            nb.append(ShellTap(row([sized(UIImageView(image: UIImage(systemName: d.kind == "pdf" ? "doc.richtext" : "book.closed")), w: 28, h: 28), column([label(d.title, t.font(14, .semibold), t.text), label("Page \(d.page) of \(d.pages)", t.font(12), t.text2)], spacing: 2), spacer()])) { OrbitShell.command("openDoc", ["id": d.id]) })
        }
        nb.forEach { ($0.subviews.first as? UIStackView)?.arrangedSubviews.first.map { ($0 as? UIImageView)?.tintColor = t.accentText } }
        let nbCard = card("Today canvas & notebooks", action: ("Notebooks", { [weak self] in self?.root?.go("/documents") }), nb)
        out.append(row([schedCard, nbCard], spacing: 14, equal: true))

        // the week
        let bars = ShellBars()
        bars.theme = t
        bars.color = t.accent
        var vals: [Double] = [], labs: [String] = []
        for i in 0..<7 {
            let d = weekStart.addingTimeInterval(Double(i) * 86400)
            vals.append((by[ShellDates.key(d)] ?? 0) / 60000)
            labs.append(ShellDates.fmt(d, "EEEEE"))
            if Calendar.current.isDateInToday(d) { bars.highlight = i }
        }
        bars.values = vals
        bars.labels = labs
        let weekMs = (0..<7).reduce(0.0) { $0 + (by[ShellDates.key(weekStart.addingTimeInterval(Double($1) * 86400))] ?? 0) }
        let doneWeek = tasks.filter { $0.str("status") == "done" && $0.str("completedAt") >= ShellDates.key(weekStart) }.count
        out.append(card("This week", action: ("Insights", { [weak self] in self?.root?.go("/analytics") }), [row([label("\(ShellDates.minutes(weekMs)) focused", t.font(14, .medium), t.text), label("\(doneWeek) tasks done", t.font(14, .medium), t.text), label("\(streak())-day streak", t.font(14, .medium), t.text), spacer()], spacing: 18), sized(bars, h: 90)]))
        return out
    }
}
