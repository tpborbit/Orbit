import UIKit
import PDFKit

// MARK: Contents: the lecture PDF's own list of chapters, in the pages panel. Each line goes to the page in this
// notebook that shows that PDF page now, however the pages were moved, added or deleted.

/// one line of a PDF's outline
struct PdfChapter {
    let title: String
    let level: Int
    /// the PDF page it points to (0-based); nil: a title only
    let index: Int?
}

struct PdfChapters {
    var list: [PdfChapter] = []
    var pageCount = 0
}

/// one line of the Contents list
struct ContentsRow: Equatable {
    let title: String
    let level: Int
    /// where it goes: the notebook's page (0-based); nil: the name of a PDF
    let page: Int?
}

enum PdfOutline {
    /// what has been read (a PDF file never changes; empty: it has no outline)
    static var store: [String: PdfChapters] = [:]
    private static let queue = DispatchQueue(label: "orbit.contents", qos: .userInitiated)

    /// (off the main thread, with its own copy of the document)
    static func read(_ doc: PDFDocument) -> PdfChapters {
        var out = PdfChapters()
        out.pageCount = doc.pageCount
        guard let root = doc.outlineRoot else { return out }
        func add(_ o: PDFOutline, _ level: Int) {
            for i in 0..<o.numberOfChildren {
                // (a damaged PDF's list can run in circles)
                guard out.list.count < 4000, let c = o.child(at: i) else { return }
                let words = (c.label ?? "").components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
                let dest: PDFDestination? = c.destination ?? (c.action as? PDFActionGoTo)?.destination
                var index: Int?
                if let p = dest?.page {
                    if let n = p.pageRef?.pageNumber { index = n - 1 } else {
                        let k = doc.index(for: p)
                        if k >= 0 && k < doc.pageCount { index = k }
                    }
                }
                out.list.append(PdfChapter(title: words.isEmpty ? "Untitled" : words.joined(separator: " "), level: level, index: index))
                if level < 8 { add(c, level + 1) }
            }
        }
        add(root, 0)
        return out
    }

    static func load(_ ids: [String], done: @escaping () -> Void) {
        queue.async {
            var got: [String: PdfChapters] = [:]
            for id in ids {
                autoreleasepool {
                    // (not on this iPad yet: asked again next time)
                    if let d = PDFDocument(url: OrbitPdf.pdfURL(id)) { got[id] = read(d) }
                }
            }
            DispatchQueue.main.async {
                for (id, c) in got { store[id] = c }
                done()
            }
        }
    }

    /// the PDFs of these pages, in the order they first come up
    static func files(_ pages: [EdPage]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for p in pages {
            if let f = p.contentsFile, seen.insert(f).inserted { out.append(f) }
        }
        return out
    }

    static func rows(_ pages: [EdPage], chapters: [String: PdfChapters], names: [String: String]) -> [ContentsRow] {
        var parts: [(file: String, rows: [ContentsRow])] = []
        for f in files(pages) {
            guard let c = chapters[f], !c.list.isEmpty else { continue }
            var at: [Int: Int] = [:]
            for (i, p) in pages.enumerated() where p.contentsFile == f && at[p.contentsIndex] == nil { at[p.contentsIndex] = i }
            let r = rows(c, at: at)
            if !r.isEmpty { parts.append((f, r)) }
        }
        if parts.count < 2 { return parts.first?.rows ?? [] }
        // several PDFs: each under its name
        var out: [ContentsRow] = []
        for (k, part) in parts.enumerated() {
            out.append(ContentsRow(title: names[part.file] ?? "PDF \(k + 1)", level: 0, page: nil))
            out += part.rows
        }
        return out
    }

    /// `at`: PDF page → where it is in the notebook now
    private static func rows(_ c: PdfChapters, at: [Int: Int]) -> [ContentsRow] {
        let list = c.list
        var goes = [Int?](repeating: nil, count: list.count)
        for (i, e) in list.enumerated() {
            guard let from = e.index else { continue }
            if let p = at[from] { goes[i] = p; continue }
            // its first page was deleted: the next page of the same chapter that's still here
            var end = c.pageCount
            for later in list[(i + 1)...] {
                if let n = later.index, n > from { end = n; break }
            }
            var k = from + 1
            while k < end {
                if let p = at[k] { goes[i] = p; break }
                k += 1
            }
        }
        var out: [ContentsRow] = []
        for (i, e) in list.enumerated() {
            var page = goes[i]
            // nothing of its own left (or only a title): where its first part goes
            var j = i + 1
            while page == nil, j < list.count, list[j].level > e.level { page = goes[j]; j += 1 }
            // all its pages are gone: no line
            if let p = page { out.append(ContentsRow(title: e.title, level: e.level, page: p)) }
        }
        return out
    }
}

/// the list itself: nested lines with their page numbers; where you are is marked
final class ContentsList: UITableView, UITableViewDataSource, UITableViewDelegate {
    weak var editor: EditorViewController?
    private(set) var lines: [ContentsRow] = []
    /// there's something to show now, or there no longer is
    var changed: (() -> Void)?
    private var names: [String: String] = [:]
    private var asked = Set<String>()
    private var loading = false
    private(set) var here: Int?
    /// the line you tapped stays marked until you move on (several slides fit on the screen)
    private var held: (line: Int, page: Int)?

    init(editor: EditorViewController) {
        self.editor = editor
        super.init(frame: .zero, style: .plain)
        backgroundColor = .clear
        separatorStyle = .none
        rowHeight = UITableView.automaticDimension
        estimatedRowHeight = 40
        dataSource = self
        delegate = self
        register(UITableViewCell.self, forCellReuseIdentifier: "c")
        accessibilityIdentifier = "pages-contents"
    }

    required init?(coder: NSCoder) { fatalError() }

    /// after the pages changed, or you moved to another page
    func refresh() {
        guard let e = editor, !e.config.board else { return }
        let files = PdfOutline.files(e.config.pages)
        let missing = files.filter { PdfOutline.store[$0] == nil && !asked.contains($0) }
        if !missing.isEmpty, !loading {
            loading = true
            asked.formUnion(missing)
            PdfOutline.load(missing) { [weak self] in
                self?.loading = false
                self?.refresh()
            }
        }
        let now = PdfOutline.rows(e.config.pages, chapters: PdfOutline.store, names: names)
        if now != lines {
            let was = lines.isEmpty
            lines = now
            held = nil
            here = place()
            reloadData()
            if was != now.isEmpty { changed?() }
            // several PDFs: their names, from the web app
            let unnamed = now.contains { $0.page == nil } ? files.filter { names[$0] == nil } : []
            if !unnamed.isEmpty { e.onCommand?(["cmd": "pdf-names", "ids": unnamed]) }
            return
        }
        moved()
    }

    /// another page is in front
    func moved() {
        let p = place()
        if p != here { here = p; reloadData() }
    }

    func named(_ n: [String: String]) {
        for (k, v) in n { names[k] = v }
        refresh()
    }

    /// the line for the page you're on: the last one at or before it
    private func place() -> Int? {
        guard let cur = editor?.currentPage else { return nil }
        if let h = held, h.page == cur, lines.indices.contains(h.line) { return h.line }
        held = nil
        var best: Int?
        for (i, l) in lines.enumerated() {
            guard let p = l.page, p <= cur else { continue }
            if let b = best, let bp = lines[b].page, bp > p { continue }
            best = i
        }
        return best
    }

    func showHere() {
        guard let h = here, h < numberOfRows(inSection: 0) else { return }
        scrollToRow(at: IndexPath(row: h, section: 0), at: .middle, animated: false)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { lines.count }

    func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "c", for: ip)
        guard let e = editor, lines.indices.contains(ip.row) else { return cell }
        let l = lines[ip.row]
        let ink = e.headerInk
        var c = UIListContentConfiguration.cell()
        c.text = l.title
        c.textProperties.numberOfLines = 3
        c.textProperties.font = .systemFont(ofSize: 13, weight: l.page == nil ? .bold : l.level == 0 ? .semibold : .regular)
        c.textProperties.color = ink.withAlphaComponent(l.page == nil ? 0.6 : l.level == 0 ? 1 : 0.85)
        c.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 9, leading: 10 + CGFloat(min(l.level, 4)) * 12, bottom: 9, trailing: 4)
        cell.contentConfiguration = c
        var bg = UIBackgroundConfiguration.clear()
        bg.cornerRadius = 10
        bg.backgroundInsets = NSDirectionalEdgeInsets(top: 1, leading: 2, bottom: 1, trailing: 2)
        bg.backgroundColor = ip.row == here ? e.accentSoft : .clear
        cell.backgroundConfiguration = bg
        if let p = l.page {
            let n = UILabel()
            n.text = "\(p + 1)"
            n.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            n.textColor = ink.withAlphaComponent(0.6)
            n.sizeToFit()
            cell.accessoryView = n
            cell.accessibilityLabel = "\(l.title), page \(p + 1)"
        } else {
            cell.accessoryView = nil
            cell.accessibilityLabel = l.title
        }
        cell.accessibilityTraits = l.page == nil ? .header : .button
        return cell
    }

    func tableView(_ tableView: UITableView, willSelectRowAt ip: IndexPath) -> IndexPath? {
        lines.indices.contains(ip.row) && lines[ip.row].page != nil ? ip : nil
    }

    func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        guard lines.indices.contains(ip.row), let p = lines[ip.row].page, let e = editor else { return }
        e.go(to: p, animated: false)
        held = (ip.row, e.currentPage)
        here = ip.row
        reloadData()
    }
}
