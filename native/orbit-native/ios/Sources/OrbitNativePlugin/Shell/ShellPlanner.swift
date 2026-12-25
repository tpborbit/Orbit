import UIKit

/// Planner: a day you plan by dragging (hours, your tasks as blocks, events, focus), the week as timelines, or the
/// month as a grid. Tap a day in the week or month to plan it; "Day page" opens its infinite canvas.
final class ShellPlanner: ShellPage {
    private var mode = 0          // 0 day, 1 week, 2 month
    /// Day / Week / Month from outside (the Paper tour)
    func show(mode m: Int) { mode = m; refresh() }
    private var month: Bool { mode == 2 }
    private var anchor = Date()
    private weak var schedule: ShellDaySchedule?
    private var monthEvents: [ObjectIdentifier: [String: Any]] = [:]
    private var ghost: UIView?

    override func build() -> [UIView] {
        let cal = Calendar.current
        let range = UISegmentedControl(items: ["Day", "Week", "Month"])
        range.selectedSegmentIndex = mode
        range.accessibilityIdentifier = "planner-range"
        range.selectedSegmentTintColor = t.accent
        range.setTitleTextAttributes([.foregroundColor: t.onAccent], for: .selected)
        range.setTitleTextAttributes([.foregroundColor: t.text], for: .normal)
        range.addAction(UIAction { [weak self] _ in self?.mode = range.selectedSegmentIndex; self?.refresh() }, for: .valueChanged)
        let unit = ["day", "week", "month"][mode]
        let prev = button("", symbol: "chevron.left") { [weak self] in self?.shift(-1) }
        prev.accessibilityLabel = "Previous \(unit)"
        let next = button("", symbol: "chevron.right") { [weak self] in self?.shift(1) }
        next.accessibilityLabel = "Next \(unit)"
        let todayB = button("Today") { [weak self] in self?.anchor = Date(); self?.refresh() }
        let addB = button("Add event", symbol: "plus", primary: true) { [weak self] in self?.addEvent() }
        let sub = mode == 0 ? ShellDates.fmt(anchor, "EEEE d MMMM yyyy") : month ? ShellDates.fmt(anchor, "MMMM yyyy") : weekTitle()
        var out: [UIView] = [header("Planner", sub, buttons: [range, row([prev, todayB, next], spacing: 4), addB])]

        let by = focusByDay()
        monthEvents = [:]
        if mode == 0 {
            out.append(contentsOf: dayView())
        } else if !month {
            let ws = ShellDates.startOfWeek(anchor)
            let events = ShellEvents.get(from: ws, to: ws.addingTimeInterval(7 * 86400)) ?? []
            for i in 0..<7 {
                let d = cal.date(byAdding: .day, value: i, to: ws)!
                let key = ShellDates.key(d)
                let d0 = cal.startOfDay(for: d), d1 = d0.addingTimeInterval(86400)
                let tl = ShellTimeline()
                tl.theme = t
                tl.day = d
                // a tap on the week opens that day (where every block is written out)
                tl.isUserInteractionEnabled = false
                var blocks: [ShellTimeline.Block] = []
                for x in st.sessions where x.str("date") == key && x.str("mode") == "focus" {
                    blocks.append(.init(start: Date(timeIntervalSince1970: x.num("startedAt") / 1000), end: Date(timeIntervalSince1970: x.num("endedAt") / 1000), color: t.accent, dashed: false, title: st.tasks.first { $0.str("id") == x.str("taskId") }?.str("title") ?? "Focus"))
                }
                let dayEvents = events.filter { $0.num("start") < d1.timeIntervalSince1970 * 1000 && $0.num("end") > d0.timeIntervalSince1970 * 1000 }
                for e in dayEvents where !e.bool("allDay") {
                    blocks.append(.init(start: Date(timeIntervalSince1970: e.num("start") / 1000), end: Date(timeIntervalSince1970: e.num("end") / 1000), color: shellColor(e.str("color"), .systemGray), dashed: true, title: e.str("title")))
                }
                for x in st.tasks where x.num("scheduledStart") > 0 {
                    let s = Date(timeIntervalSince1970: x.num("scheduledStart") / 1000)
                    if cal.isDate(s, inSameDayAs: d) { blocks.append(.init(start: s, end: s.addingTimeInterval(max(30, x.num("estimate")) * 60), color: t.accentText, dashed: true, title: x.str("title"))) }
                }
                tl.blocks = blocks
                let ms = by[key] ?? 0
                let today = cal.isDateInToday(d)
                let due = st.tasks.filter { $0.str("dueDate") == key }
                var notes: [String] = []
                if !due.isEmpty { notes.append("\(due.filter { $0.str("status") == "done" }.count)/\(due.count) tasks") }
                if !dayEvents.isEmpty { notes.append(dayEvents.prefix(3).map { $0.str("title") }.joined(separator: ", ")) }
                let notesL = label(notes.joined(separator: " · "), t.font(12), t.text2)
                notesL.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                let head = row([label(ShellDates.fmt(d, "EEE d"), t.font(16, .bold), today ? t.accentText : t.text), label(ms > 0 ? ShellDates.minutes(ms) : "", t.font(14, .medium), t.text2), spacer(), notesL])
                let c = card(nil, [head, sized(tl, h: 40)], padding: 12)
                if today { c.layer.borderWidth = 1.5; c.layer.borderColor = t.accent.cgColor }
                out.append(ShellTap(c) { [weak self] in self?.anchor = d; self?.mode = 0; self?.refresh() })
            }
            out.append(legend())
        } else {
            out.append(monthGrid(by: by))
        }
        return out
    }

    // MARK: the day

    private func dayView() -> [UIView] {
        let cal = Calendar.current
        let d = anchor
        let key = ShellDates.key(d)
        let d0 = cal.startOfDay(for: d), d1 = d0.addingTimeInterval(86400)
        var items: [ShellDaySchedule.Item] = []
        for x in st.tasks where x.num("scheduledStart") > 0 {
            let s = Date(timeIntervalSince1970: x.num("scheduledStart") / 1000)
            if cal.isDate(s, inSameDayAs: d) {
                // in its project's colour (the accent when it has none)
                let pc = st.projects.first { $0.str("id") == x.str("projectId") }.map { shellColor($0.str("color"), t.accent) } ?? t.accent
                items.append(.init(id: x.str("id"), title: x.str("title"), start: s, minutes: max(15, x.num("estimate") > 0 ? x.num("estimate") : 30), color: pc, kind: "task", done: x.str("status") == "done"))
            }
        }
        let events = ShellEvents.get(from: d0, to: d1) ?? []
        var allDay: [String] = []
        for e in events {
            if e.bool("allDay") { allDay.append(e.str("title")); continue }
            let s = max(d0, Date(timeIntervalSince1970: e.num("start") / 1000))
            let en = min(d1, Date(timeIntervalSince1970: e.num("end") / 1000))
            items.append(.init(id: e.str("id"), title: e.str("title"), start: s, minutes: max(15, en.timeIntervalSince(s) / 60), color: shellColor(e.str("color"), .systemGray), kind: "event", editable: e.bool("editable"), raw: e))
        }
        for x in st.sessions where x.str("date") == key && x.str("mode") == "focus" {
            let s = Date(timeIntervalSince1970: x.num("startedAt") / 1000)
            let what = st.tasks.first { $0.str("id") == x.str("taskId") }?.str("title") ?? "Focus"
            items.append(.init(id: "", title: "◉ " + what, start: s, minutes: max(10, x.num("elapsedMs") / 60000), color: t.accentText, kind: "focus"))
        }
        let sch = ShellDaySchedule()
        sch.theme = t
        sch.day = d
        sch.items = items
        sch.onChange = { id, start, mins in
            OrbitShell.command("updateTask", ["id": id, "patch": ["scheduledStart": start.timeIntervalSince1970 * 1000, "estimateMinutes": mins, "dueDate": ShellDates.key(start)]])
        }
        sch.onEventChange = { it, start, mins in
            let e = it.raw
            OrbitShell.command("moveEvent", ["id": it.id, "eventId": e.str("eventId"), "calendarId": e.str("calendarId"), "title": e.str("title"), "notes": e.str("notes"), "start": start.timeIntervalSince1970 * 1000, "end": start.addingTimeInterval(mins * 60).timeIntervalSince1970 * 1000])
        }
        sch.onTapTime = { [weak self] time in self?.planAt(time) }
        sch.onTapItem = { [weak self] it in self?.itemMenu(it) }
        schedule = sch
        let schCard = card(nil, [sized(sch, h: ShellDaySchedule.height)], padding: 8)

        // to plan: this day's tasks without a time (and what's overdue, today) — hold and drag one onto the hours
        let today = cal.isDateInToday(d)
        let todo = st.tasks.filter { x in
            x.str("status") != "done" && x.num("scheduledStart") <= 0 && (x.str("dueDate") == key || (today && !x.str("dueDate").isEmpty && x.str("dueDate") < key))
        }
        var list: [UIView] = []
        for x in todo.prefix(30) {
            let chip = label(x.str("title"), t.font(14, .medium), t.text, lines: 2)
            let box = UIView()
            box.backgroundColor = t.hover
            box.layer.cornerRadius = 10
            // its project's colour down the left edge
            if let pr = st.projects.first(where: { $0.str("id") == x.str("projectId") }) {
                let edge = UIView()
                edge.backgroundColor = shellColor(pr.str("color"), t.accent)
                edge.layer.cornerRadius = 2
                edge.translatesAutoresizingMaskIntoConstraints = false
                box.addSubview(edge)
                NSLayoutConstraint.activate([edge.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 3), edge.topAnchor.constraint(equalTo: box.topAnchor, constant: 6), edge.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -6), edge.widthAnchor.constraint(equalToConstant: 4)])
            }
            chip.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(chip)
            let grip = UIImageView(image: UIImage(systemName: "line.3.horizontal"))
            grip.tintColor = t.text3
            grip.translatesAutoresizingMaskIntoConstraints = false
            grip.contentMode = .scaleAspectFit
            grip.widthAnchor.constraint(equalToConstant: 18).isActive = true
            grip.heightAnchor.constraint(equalToConstant: 14).isActive = true
            chip.textAlignment = .natural
            box.addSubview(grip)
            // tick it when it's done (without planning a time for it)
            let id = x.str("id")
            let tick = ShellHitButton(frame: .zero)
            tick.setImage(UIImage(systemName: "circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 21)), for: .normal)
            tick.tintColor = t.text3
            tick.accessibilityLabel = "Mark \(x.str("title")) done"
            tick.accessibilityIdentifier = "plan-done-" + id
            let colour = t.accent
            tick.addAction(UIAction { [weak tick] _ in
                guard let b = tick else { return }
                ShellPage.tick(b, size: 21, color: colour, dim: [chip, grip]) { OrbitShell.command("toggleTask", ["id": id, "done": true]) }
            }, for: .touchUpInside)
            tick.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(tick)
            NSLayoutConstraint.activate([
                grip.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 10), grip.centerYAnchor.constraint(equalTo: box.centerYAnchor),
                tick.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -2), tick.centerYAnchor.constraint(equalTo: box.centerYAnchor),
                tick.widthAnchor.constraint(equalToConstant: 40), tick.heightAnchor.constraint(equalToConstant: 40),
                chip.leadingAnchor.constraint(equalTo: grip.trailingAnchor, constant: 8), chip.trailingAnchor.constraint(equalTo: tick.leadingAnchor, constant: -4),
                chip.topAnchor.constraint(equalTo: box.topAnchor, constant: 13), chip.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -13),
            ])
            box.accessibilityLabel = "\(x.str("title")), hold and drag onto the day"
            box.accessibilityIdentifier = "plan-" + x.str("id")
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(dragTask(_:)))
            hold.minimumPressDuration = 0.25
            box.addGestureRecognizer(hold)
            // or just tap it: it goes to the next free half hour
            box.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapTask(_:))))
            list.append(box)
        }
        if todo.isEmpty { list.append(empty("Nothing left to plan. Add a task below, or tap an empty hour.")) }
        list.append(entry("Add a task for this day…", id: "planner-day-add") { v in OrbitShell.command("addTask", ["title": v, "dueDate": key]) })
        if !allDay.isEmpty { list.insert(label("All day: " + allDay.joined(separator: ", "), t.font(12, .medium), t.text2, lines: 0), at: 0) }
        // a month to jump to any day
        let jump = UIDatePicker()
        jump.datePickerMode = .date
        jump.preferredDatePickerStyle = .compact
        jump.date = d
        jump.addAction(UIAction { [weak self, weak jump] _ in
            guard let self = self, let j = jump else { return }
            self.anchor = j.date
            self.refresh()
        }, for: .valueChanged)
        list.insert(row([label("Go to", t.font(13, .semibold), t.text2), spacer(), jump]), at: 0)
        list.append(hint("Tap a task to put it in the next free time, or hold and drag it onto the hours. Hold a block to move it; drag its bottom edge to change how long."))
        list.append(button("Open the day page", symbol: "scribble") { OrbitShell.command("dayPage", ["date": key]) })
        let side = card("To plan", list)
        // a narrow window: what's to plan above the hours
        if room < 560 { return [side, schCard] }
        side.widthAnchor.constraint(equalToConstant: 280).isActive = true
        return [row([side, schCard], spacing: 14, align: .top)]
    }

    @objc private func dragTask(_ g: UILongPressGestureRecognizer) {
        guard let v = g.view, let id = v.accessibilityIdentifier?.replacingOccurrences(of: "plan-", with: "") else { return }
        let p = g.location(in: self)
        switch g.state {
        case .began:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            let snap = v.snapshotView(afterScreenUpdates: false) ?? UIView()
            snap.frame = v.convert(v.bounds, to: self)
            snap.layer.shadowOpacity = 0.25
            snap.layer.shadowRadius = 10
            snap.alpha = 0.92
            addSubview(snap)
            ghost = snap
            v.alpha = 0.35
        case .changed:
            ghost?.center = p
            // near the top or bottom: scroll the page
            if p.y > bounds.height - 80 { scroll.contentOffset.y = min(scroll.contentSize.height - scroll.bounds.height, scroll.contentOffset.y + 12) }
            if p.y < 120 { scroll.contentOffset.y = max(0, scroll.contentOffset.y - 12) }
        default:
            v.alpha = 1
            let g0 = ghost
            ghost = nil
            g0?.removeFromSuperview()
            guard g.state == .ended, let sch = schedule, let top = g0?.frame.minY else { return }
            let inSch = g.location(in: sch)
            guard sch.bounds.contains(inSch) else { return }
            let start = sch.time(at: sch.convert(CGPoint(x: 0, y: top), from: self).y)
            let est = st.tasks.first { $0.str("id") == id }?.num("estimate") ?? 0
            OrbitShell.command("updateTask", ["id": id, "patch": ["scheduledStart": start.timeIntervalSince1970 * 1000, "estimateMinutes": est > 0 ? est : 30, "dueDate": ShellDates.key(start)]])
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    @objc private func tapTask(_ g: UITapGestureRecognizer) {
        guard let id = g.view?.accessibilityIdentifier?.replacingOccurrences(of: "plan-", with: ""), let sch = schedule else { return }
        let cal = Calendar.current
        let busy = sch.items.filter { $0.kind != "focus" }.map { ($0.start, $0.start.addingTimeInterval($0.minutes * 60)) }
        let est = st.tasks.first { $0.str("id") == id }?.num("estimate") ?? 0
        let mins = est > 0 ? est : 30
        // from now (today) or 08:00, in half hours, the first gap long enough
        var t = cal.isDateInToday(anchor) ? Date() : cal.date(bySettingHour: 8, minute: 0, second: 0, of: anchor)!
        let m = cal.component(.minute, from: t)
        t = cal.date(bySetting: .second, value: 0, of: t) ?? t
        t = t.addingTimeInterval(Double((30 - m % 30) % 30) * 60)
        let end = cal.date(bySettingHour: 23, minute: 0, second: 0, of: anchor)!
        while t < end {
            let e = t.addingTimeInterval(mins * 60)
            if !busy.contains(where: { $0.0 < e && $0.1 > t }) { break }
            t = t.addingTimeInterval(1800)
        }
        OrbitShell.command("updateTask", ["id": id, "patch": ["scheduledStart": t.timeIntervalSince1970 * 1000, "estimateMinutes": mins, "dueDate": ShellDates.key(t)]])
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        root?.toast("Planned at \(f.string(from: t))")
    }

    private func planAt(_ time: Date) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        let a = UIAlertController(title: "Plan at \(f.string(from: time))", message: nil, preferredStyle: .alert)
        a.addTextField { x in x.placeholder = "Task"; x.autocapitalizationType = .sentences; x.returnKeyType = .done }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Add", style: .default) { [weak a] _ in
            let v = (a?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespaces)
            guard !v.isEmpty else { return }
            OrbitShell.command("addTask", ["title": v, "dueDate": ShellDates.key(time), "scheduledStart": time.timeIntervalSince1970 * 1000, "estimateMinutes": 30])
        })
        root?.present(a)
    }

    private func itemMenu(_ it: ShellDaySchedule.Item) {
        if it.kind == "event" {
            // tap: change or delete it (hold to move it, drag its bottom edge for how long)
            openEvent(it.raw)
            return
        }
        guard it.kind == "task" else { return }
        let a = UIAlertController(title: it.title, message: nil, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: it.done ? "Not done" : "Mark done", style: .default) { _ in OrbitShell.command("toggleTask", ["id": it.id, "done": !it.done]) })
        a.addAction(UIAlertAction(title: "Focus on this", style: .default) { _ in OrbitShell.command("focusStart", ["taskId": it.id]) })
        a.addAction(UIAlertAction(title: "Remove from the day", style: .default) { _ in OrbitShell.command("updateTask", ["id": it.id, "patch": ["scheduledStart": NSNull()]]) })
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        root?.present(a)
    }

    private func weekTitle() -> String {
        let ws = ShellDates.startOfWeek(anchor)
        return "\(ShellDates.fmt(ws, "d MMM")) – \(ShellDates.fmt(ws.addingTimeInterval(6 * 86400), "d MMM yyyy"))"
    }

    private func shift(_ n: Int) {
        anchor = Calendar.current.date(byAdding: [.day, .weekOfYear, .month][mode], value: n, to: anchor) ?? anchor
        refresh()
    }

    private func legend() -> UIView {
        func dot(_ c: UIColor, _ text: String, dashed: Bool = false) -> UIView {
            let v = sized(UIView(), w: 14, h: 8)
            v.layer.cornerRadius = 3
            if dashed { v.layer.borderWidth = 1.5; v.layer.borderColor = c.cgColor } else { v.backgroundColor = c }
            return row([v, label(text, t.font(12), t.text2)], spacing: 6)
        }
        let dots = row([dot(t.accent, "Focus done"), dot(t.text2, "Events", dashed: true), dot(t.accentText, "Planned tasks", dashed: true), spacer()], spacing: 16)
        return column([dots, hint("Tap a day to plan it")], spacing: 6)
    }

    private func monthGrid(by: [String: Double]) -> UIView {
        let cal = Calendar.current
        let first = cal.date(from: cal.dateComponents([.year, .month], from: anchor))!
        let start = ShellDates.startOfWeek(first)
        let events = ShellEvents.get(from: start, to: start.addingTimeInterval(42 * 86400)) ?? []
        // a narrow window: the days as small squares, with a dot when something is on them
        let small = room < 520
        let names: [String] = small ? ["M", "T", "W", "T", "F", "S", "S"] : ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
        let heads: [UIView] = names.map { (n: String) -> UIView in
            let l = label(n, t.font(11, .semibold), t.text2)
            if small { l.textAlignment = .center }
            return l
        }
        let space: CGFloat = small ? 2 : 6
        var rows: [UIView] = [row(heads, spacing: space, equal: true)]
        for w in 0..<6 {
            var cells: [UIView] = []
            for i in 0..<7 {
                let d = cal.date(byAdding: .day, value: w * 7 + i, to: start)!
                let key = ShellDates.key(d)
                let inMonth = cal.isDate(d, equalTo: anchor, toGranularity: .month)
                let today = cal.isDateInToday(d)
                let n = label("\(cal.component(.day, from: d))", t.font(13, today ? .bold : .medium), today ? t.onAccent : inMonth ? t.text : t.text3)
                n.textAlignment = .center
                let badge = sized(UIView(), w: 26, h: 26)
                badge.backgroundColor = today ? t.accent : .clear
                badge.layer.cornerRadius = 13
                n.frame = CGRect(x: 0, y: 0, width: 26, height: 26)
                badge.addSubview(n)
                let number: UIView = small ? centred(badge) : row([badge, spacer()])
                var lines: [UIView] = [number]
                let d0 = d.timeIntervalSince1970 * 1000, d1 = d0 + 86_400_000
                let dayEvents = events.filter({ $0.num("start") < d1 && $0.num("end") > d0 })
                let dayTasks = st.tasks.filter { $0.str("dueDate") == key && $0.str("status") != "done" }
                // up to three chips: events, then tasks by name (like events); the rest as "+n more"
                let evShown = small ? 0 : min(dayEvents.count, dayTasks.isEmpty ? 3 : 2)
                let taskShown = small ? 0 : min(dayTasks.count, 3 - evShown)
                for e in dayEvents.prefix(evShown) {
                    let l = label(e.str("title"), t.font(10, .medium), t.text)
                    l.backgroundColor = shellColor(e.str("color"), .systemGray).withAlphaComponent(0.22)
                    l.layer.cornerRadius = 3
                    l.clipsToBounds = true
                    // tap an event in the month: change or delete it (the day box looks up which chip was tapped)
                    l.accessibilityIdentifier = "month-event"
                    monthEvents[ObjectIdentifier(l)] = e
                    lines.append(l)
                }
                for x in dayTasks.prefix(taskShown) {
                    let l = label("○ " + x.str("title"), t.font(10, .medium), t.accentText)
                    l.backgroundColor = t.accent.withAlphaComponent(0.12)
                    l.layer.cornerRadius = 3
                    l.layer.borderWidth = 0.5
                    l.layer.borderColor = t.accent.withAlphaComponent(0.45).cgColor
                    l.clipsToBounds = true
                    l.accessibilityIdentifier = "month-task"
                    lines.append(l)
                }
                let more = dayEvents.count - evShown + dayTasks.count - taskShown
                if small {
                    let mark = sized(UIView(), w: 6, h: 6)
                    mark.backgroundColor = more > 0 ? t.accent : .clear
                    mark.layer.cornerRadius = 3
                    lines.append(centred(mark))
                } else if more > 0 {
                    lines.append(label("+\(more) more", t.font(10), t.text2))
                }
                if !small, let ms = by[key], ms > 0 { lines.append(label(ShellDates.minutes(ms), t.font(10, .semibold), t.accentText)) }
                let col = column(lines, spacing: 2)
                col.alignment = .fill
                let box = UIView()
                let side: CGFloat = small ? 0 : 6
                box.backgroundColor = inMonth ? t.panel : t.hover
                box.layer.cornerRadius = 8
                col.translatesAutoresizingMaskIntoConstraints = false
                box.addSubview(col)
                NSLayoutConstraint.activate([col.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: side), col.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -side), col.topAnchor.constraint(equalTo: box.topAnchor, constant: 6), box.heightAnchor.constraint(equalToConstant: small ? 48 : 96)])
                let g = ShellTapGesture { [weak self, weak box] p in
                    guard let self = self, let box = box else { return }
                    func chip(_ v: UIView) -> UIView? {
                        if v.accessibilityIdentifier == "month-event", v.convert(v.bounds, to: box).contains(p) { return v }
                        return v.subviews.lazy.compactMap(chip).first
                    }
                    if let c = chip(box), let ev = self.monthEvents[ObjectIdentifier(c)] { self.openEvent(ev); return }
                    self.anchor = d
                    self.mode = 0
                    self.refresh()
                }
                box.addGestureRecognizer(g)
                box.isAccessibilityElement = true
                box.accessibilityTraits = .button
                let on = dayEvents.count + dayTasks.count
                box.accessibilityLabel = ShellDates.fmt(d, "EEEE d MMMM") + (on == 0 ? "" : ", \(on) planned")
                cells.append(box)
            }
            rows.append(row(cells, spacing: space, equal: true))
        }
        return column(rows, spacing: space)
    }

    /// Add event: the full editor (title, all-day, start, end, calendar, notes), starting on the day you're looking at
    private func addEvent() {
        let cal = Calendar.current
        let base = cal.isDateInToday(anchor) ? Date().addingTimeInterval(3600) : cal.date(bySettingHour: 9, minute: 0, second: 0, of: anchor) ?? anchor
        openEvent(nil, start: cal.date(bySetting: .minute, value: 0, of: base) ?? base)
    }

    func openEvent(_ e: [String: Any]?, start: Date? = nil) {
        let nav = UINavigationController(rootViewController: ShellEventEditor(event: e, start: start))
        nav.modalPresentationStyle = .formSheet
        // tall enough to see every option (alerts, link, notes) without scrolling on an iPad
        nav.preferredContentSize = CGSize(width: 560, height: 860)
        root?.present(nav)
    }
}
