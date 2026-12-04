import UIKit

/// The Planner's day: hours down the side (06:00–24:00), your planned tasks as blocks you hold and drag to move
/// (snapping to 15 minutes) or stretch from the bottom edge, events from your calendars and the focus you did.
/// Tap an empty hour to plan a task there.
final class ShellDaySchedule: UIView {
    struct Item {
        var id: String, title: String, start: Date, minutes: Double, color: UIColor
        var kind: String   // "task", "event", "focus"
        var done = false
        /// events: can it be moved here (your own, or an iPad event that isn't read-only or repeating)
        var editable = false
        var raw: [String: Any] = [:]
    }
    static let hourH: CGFloat = 60
    static let firstHour = 6, lastHour = 24
    static var height: CGFloat { CGFloat(lastHour - firstHour) * hourH + 20 }

    var theme = ShellTheme()
    var day = Date()
    var items: [Item] = [] { didSet { rebuild() } }
    /// a task moved or resized: id, new start, minutes
    var onChange: ((String, Date, Double) -> Void)?
    var onTapTime: ((Date) -> Void)?
    var onTapItem: ((Item) -> Void)?
    /// an event moved or resized
    var onEventChange: ((Item, Date, Double) -> Void)?

    private let gutter: CGFloat = 56
    private var blockViews: [UIView] = []
    private var dragging: (view: UIView, item: Item, startY: CGFloat, origin: CGRect, resize: Bool)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        accessibilityIdentifier = "planner-day"
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tappedEmpty(_:))))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: ShellDaySchedule.height) }

    private var dayStart: Date { Calendar.current.startOfDay(for: day).addingTimeInterval(Double(ShellDaySchedule.firstHour) * 3600) }

    func y(for d: Date) -> CGFloat { 10 + CGFloat(d.timeIntervalSince(dayStart) / 3600) * ShellDaySchedule.hourH }
    func time(at y: CGFloat) -> Date {
        let mins = Double((y - 10) / ShellDaySchedule.hourH * 60)
        let snapped = (mins / 15).rounded() * 15
        let maxM = Double(ShellDaySchedule.lastHour - ShellDaySchedule.firstHour) * 60 - 15
        return dayStart.addingTimeInterval(min(max(0, snapped), maxM) * 60)
    }

    override func draw(_ rect: CGRect) {
        let a: [NSAttributedString.Key: Any] = [.font: theme.font(11, .medium), .foregroundColor: theme.text3]
        for h in ShellDaySchedule.firstHour...ShellDaySchedule.lastHour {
            let yy = 10 + CGFloat(h - ShellDaySchedule.firstHour) * ShellDaySchedule.hourH
            theme.separator.setFill()
            UIRectFill(CGRect(x: gutter, y: yy, width: bounds.width - gutter, height: 0.5))
            (String(format: "%02d:00", h % 24) as NSString).draw(at: CGPoint(x: 4, y: yy - 7), withAttributes: a)
        }
        if Calendar.current.isDateInToday(day) {
            let ny = y(for: Date())
            theme.accent.setFill()
            UIRectFill(CGRect(x: gutter - 4, y: ny - 1, width: bounds.width - gutter + 4, height: 2))
            UIBezierPath(ovalIn: CGRect(x: gutter - 8, y: ny - 4, width: 8, height: 8)).fill()
        }
    }

    private func frame(for it: Item, column: Int = 0, of columns: Int = 1) -> CGRect {
        let top = y(for: it.start)
        let h = max(22, CGFloat(it.minutes / 60) * ShellDaySchedule.hourH - 2)
        let w = (bounds.width - gutter - 8) / CGFloat(columns)
        return CGRect(x: gutter + 4 + CGFloat(column) * w, y: top + 1, width: w - 4, height: h)
    }

    private func rebuild() {
        blockViews.forEach { $0.removeFromSuperview() }
        blockViews = []
        setNeedsDisplay()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard dragging == nil else { return }
        if blockViews.isEmpty { makeBlocks() }
        // side by side where they overlap
        let sorted = items.enumerated().sorted { $0.element.start < $1.element.start }
        var colEnd: [Date] = []
        var colOf: [Int: Int] = [:]
        for (i, it) in sorted {
            let c = colEnd.firstIndex { $0 <= it.start } ?? colEnd.count
            if c == colEnd.count { colEnd.append(it.start) }
            colEnd[c] = it.start.addingTimeInterval(it.minutes * 60)
            colOf[i] = c
        }
        let cols = max(1, colEnd.count)
        for (i, v) in blockViews.enumerated() where i < items.count {
            v.frame = frame(for: items[i], column: colOf[i] ?? 0, of: cols)
        }
    }

    private func makeBlocks() {
        for (i, it) in items.enumerated() {
            let v = UIView()
            v.tag = i
            v.layer.cornerRadius = 8
            v.layer.cornerCurve = .continuous
            v.clipsToBounds = true
            let task = it.kind == "task"
            v.backgroundColor = it.color.withAlphaComponent(it.kind == "focus" ? 0.35 : task ? 0.22 : 0.16)
            let bar = UIView()
            bar.backgroundColor = it.color
            bar.frame = CGRect(x: 0, y: 0, width: 4, height: 2000)
            v.addSubview(bar)
            let l = UILabel()
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            let end = it.start.addingTimeInterval(it.minutes * 60)
            let title = NSMutableAttributedString(string: it.title, attributes: [.font: theme.font(13, .semibold), .foregroundColor: theme.text, .strikethroughStyle: it.done ? 1 : 0])
            title.append(NSAttributedString(string: "  \(f.string(from: it.start))–\(f.string(from: end))", attributes: [.font: theme.font(11), .foregroundColor: theme.text2]))
            l.attributedText = title
            l.numberOfLines = 0
            l.translatesAutoresizingMaskIntoConstraints = false
            v.addSubview(l)
            NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 10), l.trailingAnchor.constraint(lessThanOrEqualTo: v.trailingAnchor, constant: -6), l.topAnchor.constraint(equalTo: v.topAnchor, constant: 3)])
            v.isAccessibilityElement = true
            v.accessibilityLabel = "\(it.title), \(f.string(from: it.start)) to \(f.string(from: end))"
            v.accessibilityIdentifier = "day-block-\(it.kind)"
            v.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tappedItem(_:))))
            if task || (it.kind == "event" && it.editable) {
                let hold = UILongPressGestureRecognizer(target: self, action: #selector(moved(_:)))
                hold.minimumPressDuration = 0.25
                v.addGestureRecognizer(hold)
                // the bottom edge: drag to make it longer or shorter
                let grip = UIView()
                grip.tag = -1
                grip.backgroundColor = .clear
                grip.translatesAutoresizingMaskIntoConstraints = false
                v.addSubview(grip)
                let line = UIView()
                line.backgroundColor = it.color.withAlphaComponent(0.7)
                line.layer.cornerRadius = 1.5
                line.translatesAutoresizingMaskIntoConstraints = false
                grip.addSubview(line)
                NSLayoutConstraint.activate([
                    grip.leadingAnchor.constraint(equalTo: v.leadingAnchor), grip.trailingAnchor.constraint(equalTo: v.trailingAnchor),
                    grip.bottomAnchor.constraint(equalTo: v.bottomAnchor), grip.heightAnchor.constraint(equalToConstant: 16),
                    line.centerXAnchor.constraint(equalTo: grip.centerXAnchor), line.bottomAnchor.constraint(equalTo: grip.bottomAnchor, constant: -4),
                    line.widthAnchor.constraint(equalToConstant: 26), line.heightAnchor.constraint(equalToConstant: 3),
                ])
                let pan = UIPanGestureRecognizer(target: self, action: #selector(resized(_:)))
                grip.addGestureRecognizer(pan)
                grip.accessibilityLabel = "Change how long"
            }
            addSubview(v)
            blockViews.append(v)
        }
    }

    @objc private func tappedEmpty(_ g: UITapGestureRecognizer) {
        let p = g.location(in: self)
        guard p.x > gutter, !blockViews.contains(where: { $0.frame.contains(p) }) else { return }
        onTapTime?(time(at: p.y - ShellDaySchedule.hourH / 4))
    }

    @objc private func tappedItem(_ g: UITapGestureRecognizer) {
        guard let v = g.view, v.tag >= 0, v.tag < items.count else { return }
        onTapItem?(items[v.tag])
    }

    @objc private func moved(_ g: UILongPressGestureRecognizer) {
        guard let v = g.view, v.tag < items.count else { return }
        let p = g.location(in: self)
        switch g.state {
        case .began:
            dragging = (v, items[v.tag], p.y, v.frame, false)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            bringSubviewToFront(v)
            UIView.animate(withDuration: 0.15) { v.transform = CGAffineTransform(scaleX: 1.03, y: 1.03); v.alpha = 0.9 }
        case .changed:
            guard let d = dragging else { return }
            let t = time(at: d.origin.minY - 1 + (p.y - d.startY))
            var f = d.origin
            f.origin.y = y(for: t) + 1
            if f.minY != v.frame.minY { UISelectionFeedbackGenerator().selectionChanged() }
            v.frame = f
        default:
            guard let d = dragging else { return }
            dragging = nil
            UIView.animate(withDuration: 0.15) { v.transform = .identity; v.alpha = 1 }
            let t = time(at: v.frame.minY - 1)
            if g.state == .ended, abs(t.timeIntervalSince(d.item.start)) >= 60 {
                items[v.tag].start = t
                if d.item.kind == "task" { onChange?(d.item.id, t, d.item.minutes) } else { onEventChange?(d.item, t, d.item.minutes) }
            } else { setNeedsLayout() }
        }
    }

    @objc private func resized(_ g: UIPanGestureRecognizer) {
        guard let v = g.view?.superview, v.tag < items.count else { return }
        let p = g.location(in: self)
        switch g.state {
        case .began:
            dragging = (v, items[v.tag], p.y, v.frame, true)
        case .changed:
            guard let d = dragging else { return }
            let mins = max(15, ((Double((d.origin.height + p.y - d.startY) / ShellDaySchedule.hourH) * 60) / 15).rounded() * 15)
            var f = v.frame
            f.size.height = CGFloat(mins / 60) * ShellDaySchedule.hourH - 2
            if f.height != v.frame.height { UISelectionFeedbackGenerator().selectionChanged() }
            v.frame = f
        default:
            guard let d = dragging else { return }
            dragging = nil
            let mins = max(15, (Double((v.frame.height + 2) / ShellDaySchedule.hourH * 60) / 15).rounded() * 15)
            if g.state == .ended, mins != d.item.minutes {
                items[v.tag].minutes = mins
                if d.item.kind == "task" { onChange?(d.item.id, d.item.start, mins) } else { onEventChange?(d.item, d.item.start, mins) }
            } else { setNeedsLayout() }
        }
    }
}
