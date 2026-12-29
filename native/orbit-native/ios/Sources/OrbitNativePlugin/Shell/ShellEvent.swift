import UIKit
import UserNotifications

/// Add or change an event, with everything the Calendar app has: title, place, all-day, start and end, repeat (and when
/// it stops), which calendar (Orbit or any of your iPad's calendars — changing it moves the event), colour, two alerts,
/// a link and notes — and Delete. Read-only calendars say where to change them instead.
final class ShellEventEditor: UITableViewController {
    private var event: [String: Any]?
    private let titleField = UITextField()
    private let placeField = UITextField()
    private let urlField = UITextField()
    private let notes = UITextView()
    private var allDay = false
    private var start: Date
    private var end: Date
    private var target = UserDefaults.standard.string(forKey: "orbit-event-target") ?? "orbit"
    private var repeatRule = ""
    private var repeatUntil: Date?
    private var alerts: [Int] = []
    private var color = "#0a84ff"
    /// the id a new Orbit event gets (so its alerts can be found again)
    private let newId = UUID().uuidString.lowercased()

    static let repeats: [(String, String)] = [("", "Never"), ("daily", "Every day"), ("weekdays", "Every weekday (Mon–Fri)"), ("weekly", "Every week"), ("biweekly", "Every 2 weeks"), ("monthly", "Every month"), ("yearly", "Every year")]
    static let alertChoices: [(Int, String)] = [(0, "At time of event"), (5, "5 minutes before"), (10, "10 minutes before"), (15, "15 minutes before"), (30, "30 minutes before"), (60, "1 hour before"), (120, "2 hours before"), (1440, "1 day before"), (2880, "2 days before"), (10080, "1 week before")]
    static let colors: [(String, String)] = [("#0a84ff", "Blue"), ("#ff3b30", "Red"), ("#ff9500", "Orange"), ("#ffcc00", "Yellow"), ("#34c759", "Green"), ("#30b0c7", "Teal"), ("#af52de", "Purple"), ("#ff2d55", "Pink"), ("#a2845e", "Brown"), ("#8e8e93", "Grey")]

    /// an event from the state's events list, or nil for a new one (starting at `start`)
    init(event: [String: Any]?, start: Date? = nil) {
        self.event = event
        let s = event.map { Date(timeIntervalSince1970: $0.num("start") / 1000) } ?? start ?? Calendar.current.date(bySetting: .minute, value: 0, of: Date().addingTimeInterval(3600)) ?? Date()
        self.start = s
        self.end = event.map { Date(timeIntervalSince1970: $0.num("end") / 1000) } ?? s.addingTimeInterval(3600)
        super.init(style: .insetGrouped)
        allDay = event?.bool("allDay") ?? false
        if allDay { end = end.addingTimeInterval(-86400) } // shown as the last day, not the day after
        title = event == nil ? "New event" : "Event"
        if let e = event {
            target = e.str("eventId").isEmpty ? "orbit" : e.str("calendarId")
            repeatRule = e.str("repeat")
            repeatUntil = e.str("repeatUntil").isEmpty ? nil : ShellDates.parse(e.str("repeatUntil"))
            alerts = (e["alerts"] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue } ?? []
            if !e.str("color").isEmpty { color = e.str("color") }
        }
        // the calendar last used (if it's still there)
        let targets = OrbitShell.state.raw["eventTargets"] as? [[String: Any]] ?? []
        if !targets.contains(where: { $0.str("id") == target }) { target = "orbit" }
    }
    required init?(coder: NSCoder) { fatalError() }

    private var isDevice: Bool { !(event?.str("eventId").isEmpty ?? true) }
    private var readOnly: Bool { event != nil && !(event?.bool("editable") ?? true) }
    private var targets: [[String: Any]] { OrbitShell.state.raw["eventTargets"] as? [[String: Any]] ?? [["id": "orbit", "label": "Samut", "color": "#0a84ff"]] }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "event-editor"
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        if !readOnly {
            let save = UIBarButtonItem(title: event == nil ? "Add" : "Save", primaryAction: UIAction { [weak self] _ in self?.save() })
            save.style = .done
            save.accessibilityIdentifier = "event-save"
            navigationItem.rightBarButtonItem = save
        }
        for (f, ph, txt, id) in [(titleField, "Title", event?.str("title"), "event-title"), (placeField, "Location or video call", event?.str("location"), "event-location"), (urlField, "URL", event?.str("url"), "event-url")] {
            f.text = txt
            f.placeholder = ph
            f.isEnabled = !readOnly
            f.accessibilityIdentifier = id
            f.clearButtonMode = .whileEditing
        }
        titleField.font = .systemFont(ofSize: 18, weight: .semibold)
        titleField.autocapitalizationType = .sentences
        placeField.autocapitalizationType = .words
        urlField.keyboardType = .URL
        urlField.autocapitalizationType = .none
        urlField.autocorrectionType = .no
        notes.text = event?.str("notes")
        notes.font = .systemFont(ofSize: 16)
        notes.backgroundColor = .clear
        notes.isEditable = !readOnly
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if event == nil { titleField.becomeFirstResponder() }
    }

    private func save() {
        var cal = Calendar.current
        cal.timeZone = .current
        let s = allDay ? cal.startOfDay(for: start) : start
        var e = allDay ? cal.startOfDay(for: max(end, start)).addingTimeInterval(86400) : end
        if !allDay && e <= s { e = s.addingTimeInterval(3600) }
        var p: [String: Any] = [
            "title": titleField.text ?? "", "allDay": allDay, "notes": notes.text ?? "",
            "location": placeField.text ?? "", "url": urlField.text ?? "",
            "start": s.timeIntervalSince1970 * 1000, "end": e.timeIntervalSince1970 * 1000,
            "repeat": repeatRule, "repeatUntil": repeatRule.isEmpty ? "" : repeatUntil.map { ShellDates.key($0) } ?? "",
            "alerts": alerts, "color": color, "target": target,
        ]
        if let ev = event {
            p["id"] = ev.str("id")
            p["eventId"] = ev.str("eventId")
            p["calendarId"] = ev.str("calendarId")
            p["recurring"] = ev.bool("recurring")
            p["occurrence"] = ev.num("occurrence")
        } else {
            p["newId"] = newId
        }
        UserDefaults.standard.set(target, forKey: "orbit-event-target")
        OrbitShell.command("saveEvent", p)
        // Orbit's own events: the iPad reminds you (the iPad's calendars remind you themselves)
        let baseId = event.map { $0.str("id").components(separatedBy: "@").first ?? "" } ?? newId
        ShellEventEditor.scheduleAlerts(id: baseId, title: titleField.text ?? "Event", start: s, repeatRule: repeatRule, until: repeatUntil, alerts: target == "orbit" ? alerts : [])
        dismiss(animated: true)
    }

    /// local reminders for an Orbit event: each alert, for the next few times it happens
    static func scheduleAlerts(id: String, title: String, start: Date, repeatRule: String, until: Date?, alerts: [Int]) {
        let c = UNUserNotificationCenter.current()
        c.getPendingNotificationRequests { reqs in
            c.removePendingNotificationRequests(withIdentifiers: reqs.map { $0.identifier }.filter { $0.hasPrefix("orbit-ev-\(id)-") })
            guard !alerts.isEmpty else { return }
            c.requestAuthorization(options: [.alert, .sound]) { ok, _ in
                guard ok else { return }
                var times: [Date] = []
                var d = start
                var n = 0
                let cal = Calendar.current
                let day = cal.component(.day, from: start)
                let stop = until.map { cal.startOfDay(for: $0).addingTimeInterval(86400) } ?? Date().addingTimeInterval(86400 * 400)
                for _ in 0..<200 where times.count < 8 && d < stop {
                    // (a month without that day has no event then, so no reminder either)
                    let skipped = (repeatRule == "weekdays" && cal.isDateInWeekend(d)) || (repeatRule == "monthly" && cal.component(.day, from: d) != day)
                    if d > Date() && !skipped { times.append(d) }
                    n += 1
                    switch repeatRule {
                    case "daily", "weekdays": d = cal.date(byAdding: .day, value: 1, to: d)!
                    case "weekly": d = cal.date(byAdding: .day, value: 7, to: d)!
                    case "biweekly": d = cal.date(byAdding: .day, value: 14, to: d)!
                    case "monthly": d = cal.date(byAdding: .month, value: n, to: start)!
                    case "yearly": d = cal.date(byAdding: .year, value: 1, to: d)!
                    default: d = stop
                    }
                }
                let f = DateFormatter()
                f.dateStyle = .none
                f.timeStyle = .short
                for (i, t) in times.enumerated() {
                    for m in alerts {
                        let fire = t.addingTimeInterval(Double(-m * 60))
                        guard fire > Date() else { continue }
                        let n = UNMutableNotificationContent()
                        n.title = title.isEmpty ? "Event" : title
                        n.body = m == 0 ? "Now · \(f.string(from: t))" : "\(ShellEventEditor.alertChoices.first { $0.0 == m }?.1.replacingOccurrences(of: " before", with: "") ?? "\(m) minutes") · \(f.string(from: t))"
                        n.sound = .default
                        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                        c.add(UNNotificationRequest(identifier: "orbit-ev-\(id)-\(i)-\(m)", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
                    }
                }
            }
        }
    }

    private func delete() {
        guard let e = event else { return }
        let rep = !e.str("repeat").isEmpty || e.bool("recurring")
        let a = UIAlertController(title: "Delete “\(e.str("title"))”?", message: rep ? "Every repeat of it is deleted." : isDevice ? "It's also removed from your \(OrbitDevice.name)'s calendar." : nil, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            OrbitShell.command("deleteEvent", ["id": e.str("id"), "eventId": e.str("eventId"), "calendarId": e.str("calendarId")])
            ShellEventEditor.scheduleAlerts(id: e.str("id").components(separatedBy: "@").first ?? "", title: "", start: Date(), repeatRule: "", until: nil, alerts: [])
            self?.dismiss(animated: true)
        })
        present(a, animated: true)
    }

    // sections: 0 title + place, 1 when + repeat, 2 calendar + colour, 3 alerts, 4 link + notes, 5 delete / read-only note
    private enum Row { case title, place, allDay, starts, ends, repeatRow, repeatEnd, repeatEndDate, calendar, connect, color, alert1, alert2, url, notes, delete }
    private var rows: [[Row]] {
        var when: [Row] = [.allDay, .starts, .ends, .repeatRow]
        if !repeatRule.isEmpty { when.append(.repeatEnd); if repeatUntil != nil { when.append(.repeatEndDate) } }
        var cal: [Row] = [.calendar]
        if targets.count <= 1 { cal.append(.connect) }
        if target == "orbit" { cal.append(.color) }
        return [[.title, .place], when, cal, alerts.isEmpty ? [.alert1] : [.alert1, .alert2], [.url, .notes], event == nil ? [] : [.delete]]
    }
    override func numberOfSections(in tableView: UITableView) -> Int { rows.count }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows[section].count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { [nil, "When", "Calendar", "Alerts", "More", nil][section] }
    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 1, event?.bool("recurring") == true { return "This repeats: a change applies to this time and the later ones." }
        if section == 1, let id = event?.str("id"), id.contains("@") || !(event?.str("repeat").isEmpty ?? true) { return "This repeats: a change applies to every time." }
        if section == 2, event != nil, !readOnly { return "Pick another calendar to move the event there." }
        if section == 3, target != "orbit", !alerts.isEmpty { return "Your \(OrbitDevice.name)'s calendar reminds you." }
        return nil
    }
    override func tableView(_ tableView: UITableView, heightForRowAt ip: IndexPath) -> CGFloat { rows[ip.section][ip.row] == .notes ? 130 : UITableView.automaticDimension }

    private func embed(_ v: UIView, _ c: UITableViewCell) {
        v.translatesAutoresizingMaskIntoConstraints = false
        c.contentView.addSubview(v)
        NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: c.contentView.layoutMarginsGuide.leadingAnchor), v.trailingAnchor.constraint(equalTo: c.contentView.layoutMarginsGuide.trailingAnchor), v.topAnchor.constraint(equalTo: c.contentView.topAnchor, constant: 10), v.bottomAnchor.constraint(equalTo: c.contentView.bottomAnchor, constant: -10)])
    }

    private func picker(_ date: Date, dateOnly: Bool = false, _ set: @escaping (Date) -> Void) -> UIDatePicker {
        let p = UIDatePicker()
        p.datePickerMode = allDay || dateOnly ? .date : .dateAndTime
        p.preferredDatePickerStyle = .compact
        p.minuteInterval = 5
        p.date = date
        p.isEnabled = !readOnly
        p.addAction(UIAction { [weak p] _ in if let d = p?.date { set(d) } }, for: .valueChanged)
        p.sizeToFit()
        return p
    }

    /// a row with a value on the right that opens a menu of choices
    private func menuRow(_ c: UITableViewCell, _ cfg: inout UIListContentConfiguration, _ title: String, _ value: String, id: String, _ menu: UIMenu) {
        cfg.text = title
        cfg.secondaryText = value
        let b = UIButton(type: .system)
        b.menu = menu
        b.showsMenuAsPrimaryAction = true
        b.isEnabled = !readOnly
        b.accessibilityLabel = title
        b.accessibilityIdentifier = id
        b.translatesAutoresizingMaskIntoConstraints = false
        c.contentView.addSubview(b)
        NSLayoutConstraint.activate([b.leadingAnchor.constraint(equalTo: c.contentView.leadingAnchor), b.trailingAnchor.constraint(equalTo: c.contentView.trailingAnchor), b.topAnchor.constraint(equalTo: c.contentView.topAnchor), b.bottomAnchor.constraint(equalTo: c.contentView.bottomAnchor)])
        c.accessoryType = readOnly ? .none : .disclosureIndicator
    }

    private func dot(_ hex: String) -> UIImage? {
        UIImage(systemName: "circle.fill")?.withTintColor(shellColor(hex, .systemBlue), renderingMode: .alwaysOriginal)
    }

    private func alertMenu(_ i: Int) -> UIMenu {
        let none = UIAction(title: "None", state: alerts.count <= i ? .on : .off) { [weak self] _ in
            guard let self = self else { return }
            if self.alerts.count > i { self.alerts.remove(at: i) }
            self.tableView.reloadData()
        }
        return UIMenu(children: [none] + ShellEventEditor.alertChoices.map { m, label in
            UIAction(title: label, state: alerts.count > i && alerts[i] == m ? .on : .off) { [weak self] _ in
                guard let self = self else { return }
                if self.alerts.count > i { self.alerts[i] = m } else { self.alerts.append(m) }
                self.tableView.reloadData()
            }
        })
    }

    private func alertText(_ i: Int) -> String {
        guard alerts.count > i else { return "None" }
        return ShellEventEditor.alertChoices.first { $0.0 == alerts[i] }?.1 ?? "\(alerts[i]) minutes before"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .value1, reuseIdentifier: nil)
        c.selectionStyle = .none
        var cfg = UIListContentConfiguration.valueCell()
        switch rows[ip.section][ip.row] {
        case .title:
            embed(titleField, c)
            return c
        case .place:
            let i = UIImageView(image: UIImage(systemName: "mappin.and.ellipse"))
            i.tintColor = .secondaryLabel
            i.setContentHuggingPriority(.required, for: .horizontal)
            let st = UIStackView(arrangedSubviews: [i, placeField])
            st.spacing = 10
            embed(st, c)
            return c
        case .allDay:
            cfg.text = "All day"
            let sw = UISwitch()
            sw.isOn = allDay
            sw.isEnabled = !readOnly
            sw.accessibilityIdentifier = "event-allday"
            sw.addAction(UIAction { [weak self, weak sw] _ in self?.allDay = sw?.isOn ?? false; self?.tableView.reloadData() }, for: .valueChanged)
            c.accessoryView = sw
        case .starts:
            cfg.text = "Starts"
            c.accessoryView = picker(start) { [weak self] d in
                guard let self = self else { return }
                let len = self.end.timeIntervalSince(self.start)
                self.start = d
                self.end = d.addingTimeInterval(max(self.allDay ? 0 : 900, len))
                self.tableView.reloadData()
            }
        case .ends:
            cfg.text = "Ends"
            c.accessoryView = picker(end) { [weak self] d in self?.end = d }
        case .repeatRow:
            var m = cfg
            menuRow(c, &m, "Repeat", ShellEventEditor.repeats.first { $0.0 == repeatRule }?.1 ?? "Never", id: "event-repeat", UIMenu(children: ShellEventEditor.repeats.map { k, label in
                UIAction(title: label, state: k == repeatRule ? .on : .off) { [weak self] _ in self?.repeatRule = k; self?.tableView.reloadData() }
            }))
            cfg = m
        case .repeatEnd:
            var m = cfg
            menuRow(c, &m, "End repeat", repeatUntil == nil ? "Never" : "On date", id: "event-repeat-end", UIMenu(children: [
                UIAction(title: "Never", state: repeatUntil == nil ? .on : .off) { [weak self] _ in self?.repeatUntil = nil; self?.tableView.reloadData() },
                UIAction(title: "On date", state: repeatUntil != nil ? .on : .off) { [weak self] _ in
                    guard let self = self else { return }
                    self.repeatUntil = self.repeatUntil ?? Calendar.current.date(byAdding: .month, value: 1, to: self.start)
                    self.tableView.reloadData()
                },
            ]))
            cfg = m
        case .repeatEndDate:
            cfg.text = "Last time"
            c.accessoryView = picker(repeatUntil ?? start, dateOnly: true) { [weak self] d in self?.repeatUntil = d }
        case .calendar:
            let cur = targets.first { $0.str("id") == target }
            var m = cfg
            let canMove = !readOnly
            menuRow(c, &m, "Calendar", cur?.str("label") ?? "Samut", id: "event-calendar", UIMenu(title: "Add to", children: targets.map { x in
                UIAction(title: x.str("label"), image: dot(x.str("color")), state: x.str("id") == target ? .on : .off) { [weak self] _ in
                    self?.target = x.str("id")
                    self?.tableView.reloadData()
                }
            }))
            if !canMove { c.accessoryType = .none }
            m.image = dot(cur?.str("color") ?? "#0a84ff")
            cfg = m
        case .connect:
            cfg.text = "Show my \(OrbitDevice.name) calendars…"
            cfg.secondaryText = "iCloud, Google, Outlook"
            cfg.textProperties.color = view.tintColor
            c.selectionStyle = .default
            c.accessibilityIdentifier = "event-connect"
        case .color:
            var m = cfg
            menuRow(c, &m, "Colour", ShellEventEditor.colors.first { $0.0 == color }?.1 ?? "Custom", id: "event-color", UIMenu(children: ShellEventEditor.colors.map { hex, label in
                UIAction(title: label, image: dot(hex), state: hex == color ? .on : .off) { [weak self] _ in self?.color = hex; self?.tableView.reloadData() }
            }))
            m.image = dot(color)
            cfg = m
        case .alert1:
            var m = cfg
            menuRow(c, &m, "Alert", alertText(0), id: "event-alert", alertMenu(0))
            cfg = m
        case .alert2:
            var m = cfg
            menuRow(c, &m, "Second alert", alertText(1), id: "event-alert2", alertMenu(1))
            cfg = m
        case .url:
            let i = UIImageView(image: UIImage(systemName: "link"))
            i.tintColor = .secondaryLabel
            i.setContentHuggingPriority(.required, for: .horizontal)
            let st = UIStackView(arrangedSubviews: [i, urlField])
            st.spacing = 10
            embed(st, c)
            return c
        case .notes:
            embed(notes, c)
            return c
        case .delete:
            if readOnly {
                cfg.text = "This calendar is read-only: change it in the Calendar app"
                cfg.textProperties.color = .secondaryLabel
            } else {
                cfg.text = "Delete event"
                cfg.textProperties.color = .systemRed
                c.selectionStyle = .default
                c.accessibilityIdentifier = "event-delete"
            }
        }
        c.contentConfiguration = cfg
        // the menu buttons sit over the row's text (set after it, so they're on top and get the tap)
        for b in c.contentView.subviews where b is UIButton { c.contentView.bringSubviewToFront(b) }
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        switch rows[ip.section][ip.row] {
        case .delete where !readOnly: delete()
        case .connect:
            OrbitShell.command("connectCalendars")
            // the list of calendars comes back with the next state
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.tableView.reloadData() }
        default: break
        }
    }
}
