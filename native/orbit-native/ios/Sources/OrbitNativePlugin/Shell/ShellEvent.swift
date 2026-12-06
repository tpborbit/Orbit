import UIKit

/// Add or change an event (as in the web app): title, all-day, start and end, which calendar (Orbit or one of your
/// iPad's calendars), notes — and Delete for an event that's already there. Repeating or read-only iPad events say
/// where to change them instead.
final class ShellEventEditor: UITableViewController {
    private var event: [String: Any]?
    private let titleField = UITextField()
    private let notes = UITextView()
    private var allDay = false
    private var start: Date
    private var end: Date
    private var target = "orbit"

    /// an event from the state's events list, or nil for a new one (starting at `start`)
    init(event: [String: Any]?, start: Date? = nil) {
        self.event = event
        let s = event.map { Date(timeIntervalSince1970: $0.num("start") / 1000) } ?? start ?? Calendar.current.date(bySetting: .minute, value: 0, of: Date().addingTimeInterval(3600)) ?? Date()
        self.start = s
        self.end = event.map { Date(timeIntervalSince1970: $0.num("end") / 1000) } ?? s.addingTimeInterval(3600)
        super.init(style: .insetGrouped)
        allDay = event?.bool("allDay") ?? false
        title = event == nil ? "New event" : "Event"
    }
    required init?(coder: NSCoder) { fatalError() }

    private var isDevice: Bool { !(event?.str("eventId").isEmpty ?? true) }
    private var readOnly: Bool { event != nil && !(event?.bool("editable") ?? true) }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "event-editor"
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        if !readOnly {
            let save = UIBarButtonItem(title: event == nil ? "Add" : "Save", primaryAction: UIAction { [weak self] _ in self?.save() })
            save.style = .done
            navigationItem.rightBarButtonItem = save
        }
        titleField.text = event?.str("title")
        titleField.placeholder = "Title"
        titleField.autocapitalizationType = .sentences
        titleField.isEnabled = !readOnly
        titleField.accessibilityIdentifier = "event-title"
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
        var p: [String: Any] = [
            "title": titleField.text ?? "", "allDay": allDay, "notes": notes.text ?? "",
            "start": (allDay ? Calendar.current.startOfDay(for: start) : start).timeIntervalSince1970 * 1000,
            "end": (allDay ? Calendar.current.startOfDay(for: end).addingTimeInterval(86400) : end).timeIntervalSince1970 * 1000,
        ]
        if let e = event {
            p["id"] = e.str("id")
            p["eventId"] = e.str("eventId")
            p["calendarId"] = e.str("calendarId")
            p["color"] = e.str("color")
        } else {
            p["target"] = target
        }
        OrbitShell.command("saveEvent", p)
        dismiss(animated: true)
    }

    private func delete() {
        guard let e = event else { return }
        let a = UIAlertController(title: "Delete “\(e.str("title"))”?", message: isDevice ? "It's also removed from your iPad's calendar." : nil, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            OrbitShell.command("deleteEvent", ["id": e.str("id"), "eventId": e.str("eventId"), "calendarId": e.str("calendarId")])
            self?.dismiss(animated: true)
        })
        present(a, animated: true)
    }

    // sections: 0 title, 1 when, 2 calendar (new only), 3 notes, 4 delete / read-only note
    override func numberOfSections(in tableView: UITableView) -> Int { 5 }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { [nil, "When", event == nil ? "Calendar" : nil, "Notes", nil][section] }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return 1
        case 1: return 3
        case 2: return event == nil ? 1 : 0
        case 3: return 1
        default: return event == nil ? 0 : 1
        }
    }
    override func tableView(_ tableView: UITableView, heightForRowAt ip: IndexPath) -> CGFloat { ip.section == 3 ? 120 : UITableView.automaticDimension }

    private func embed(_ v: UIView, _ c: UITableViewCell) {
        v.translatesAutoresizingMaskIntoConstraints = false
        c.contentView.addSubview(v)
        NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: c.contentView.layoutMarginsGuide.leadingAnchor), v.trailingAnchor.constraint(equalTo: c.contentView.layoutMarginsGuide.trailingAnchor), v.topAnchor.constraint(equalTo: c.contentView.topAnchor, constant: 8), v.bottomAnchor.constraint(equalTo: c.contentView.bottomAnchor, constant: -8)])
    }

    private func picker(_ date: Date, _ set: @escaping (Date) -> Void) -> UIDatePicker {
        let p = UIDatePicker()
        p.datePickerMode = allDay ? .date : .dateAndTime
        p.preferredDatePickerStyle = .compact
        p.minuteInterval = 5
        p.date = date
        p.isEnabled = !readOnly
        p.addAction(UIAction { [weak p] _ in if let d = p?.date { set(d) } }, for: .valueChanged)
        return p
    }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = UITableViewCell(style: .value1, reuseIdentifier: nil)
        c.selectionStyle = .none
        var cfg = UIListContentConfiguration.valueCell()
        switch (ip.section, ip.row) {
        case (0, _):
            embed(titleField, c)
            return c
        case (1, 0):
            cfg.text = "All day"
            let sw = UISwitch()
            sw.isOn = allDay
            sw.isEnabled = !readOnly
            sw.addAction(UIAction { [weak self, weak sw] _ in self?.allDay = sw?.isOn ?? false; self?.tableView.reloadSections(IndexSet(integer: 1), with: .none) }, for: .valueChanged)
            c.accessoryView = sw
        case (1, 1):
            cfg.text = "Starts"
            c.accessoryView = picker(start) { [weak self] d in
                guard let self = self else { return }
                let len = self.end.timeIntervalSince(self.start)
                self.start = d
                self.end = d.addingTimeInterval(max(900, len))
                self.tableView.reloadRows(at: [IndexPath(row: 2, section: 1)], with: .none)
            }
            c.accessoryView?.sizeToFit()
        case (1, _):
            cfg.text = "Ends"
            c.accessoryView = picker(end) { [weak self] d in self?.end = d }
            c.accessoryView?.sizeToFit()
        case (2, _):
            let targets = OrbitShell.state.raw["eventTargets"] as? [[String: Any]] ?? []
            cfg.text = "Calendar"
            cfg.secondaryText = targets.first { $0.str("id") == target }?.str("label") ?? "Orbit"
            let b = UIButton(type: .system)
            b.menu = UIMenu(children: targets.map { x in UIAction(title: x.str("label"), state: x.str("id") == target ? .on : .off) { [weak self] _ in self?.target = x.str("id"); self?.tableView.reloadSections(IndexSet(integer: 2), with: .none) } })
            b.showsMenuAsPrimaryAction = true
            b.accessibilityLabel = "Calendar"
            b.translatesAutoresizingMaskIntoConstraints = false
            c.contentView.addSubview(b)
            NSLayoutConstraint.activate([b.leadingAnchor.constraint(equalTo: c.contentView.leadingAnchor), b.trailingAnchor.constraint(equalTo: c.contentView.trailingAnchor), b.topAnchor.constraint(equalTo: c.contentView.topAnchor), b.bottomAnchor.constraint(equalTo: c.contentView.bottomAnchor)])
        case (3, _):
            embed(notes, c)
            return c
        default:
            if readOnly {
                cfg.text = "A repeating or read-only event: change it in the Calendar app"
                cfg.textProperties.color = .secondaryLabel
            } else {
                cfg.text = "Delete event"
                cfg.textProperties.color = .systemRed
                c.selectionStyle = .default
            }
        }
        c.contentConfiguration = cfg
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        if ip.section == 4 && !readOnly { delete() }
    }
}
