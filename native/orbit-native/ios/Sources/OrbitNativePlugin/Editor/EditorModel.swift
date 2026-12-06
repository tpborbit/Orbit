import Foundation
import CoreGraphics
import UIKit
import OrbitInk

/// One page of the document, as the web app describes it.
struct EdPage {
    let id: String
    /// `${docId}:${pageId}` — the ownerId of the page's objects
    let ownerId: String
    let width: Double
    let height: Double
    /// "pdf" or "template"
    let kind: String
    let template: String
    let fileId: String?
    let pdfIndex: Int
    let flagged: Bool

    init?(_ d: [String: Any], docId: String) {
        guard let id = d["id"] as? String else { return nil }
        self.id = id
        ownerId = "\(docId):\(id)"
        width = num(d["width"], 595)
        height = num(d["height"], 842)
        kind = d["kind"] as? String ?? "template"
        template = d["template"] as? String ?? "blank"
        fileId = d["fileId"] as? String
        pdfIndex = Int(num(d["index"], 0))
        flagged = d["flagged"] as? Bool ?? false
    }
}

func num(_ v: Any?, _ fallback: Double = 0) -> Double {
    if let n = v as? NSNumber { return n.doubleValue }
    if let d = v as? Double { return d }
    return fallback
}

/// A canvas item. The original JSON is kept, so fields this editor doesn't know survive untouched.
struct EdObject {
    var raw: [String: Any]
    let id: String
    let ownerId: String
    let type: String
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var rotation: Double
    var z: Double
    // strokes
    var tool: InkTool = .pen
    var color: String = "#1d1d1f"
    var size: Double = 2
    var opacity: Double = 1
    var points: [Double] = []
    var pressure: Bool = false
    /// changes whenever the object changes (layers are rebuilt only then)
    var version: Int = 0

    init?(_ d: [String: Any]) {
        guard let id = d["id"] as? String, let owner = d["ownerId"] as? String, let type = d["type"] as? String else { return nil }
        raw = d
        self.id = id
        ownerId = owner
        self.type = type
        x = num(d["x"]); y = num(d["y"]); width = num(d["width"]); height = num(d["height"])
        rotation = num(d["rotation"]); z = num(d["z"])
        if type == "stroke", let data = d["data"] as? [String: Any] {
            tool = InkTool(rawValue: data["tool"] as? String ?? "pen") ?? .pen
            color = data["color"] as? String ?? "#1d1d1f"
            size = num(data["size"], 2)
            opacity = num(data["opacity"], Ink.preset(tool).opacity)
            points = (data["points"] as? [Any])?.map { num($0) } ?? []
            pressure = data["pressure"] as? Bool ?? false
        }
    }

    var isStroke: Bool { type == "stroke" }
    /// when it was written (epoch ms), for recording playback
    var createdMs: Double {
        guard let s = raw["createdAt"] as? String, let d = isoParser.date(from: s) ?? isoParserPlain.date(from: s) else { return 0 }
        return d.timeIntervalSince1970 * 1000
    }
    var locked: Bool { raw["locked"] as? Bool ?? false }
    var groupId: String? { raw["groupId"] as? String }

    static func newStroke(ownerId: String, z: Double, abs: [Double], tool: InkTool, color: String, size: Double, pressure: Bool) -> EdObject {
        let g = Ink.geometry(abs, size: size)
        let now = isoNow()
        let d: [String: Any] = [
            "id": newId(), "ownerId": ownerId, "type": "stroke",
            "x": g.x, "y": g.y, "width": g.width, "height": g.height,
            "rotation": 0, "z": z, "locked": false,
            "data": ["tool": tool.rawValue, "color": color, "size": size, "opacity": Ink.preset(tool).opacity, "points": g.points, "pressure": pressure],
            "createdAt": now, "updatedAt": now,
        ]
        return EdObject(d)!
    }

    /// JSON for the web app (with this editor's changes written back)
    func json() -> [String: Any] {
        var d = raw
        d["x"] = x; d["y"] = y; d["width"] = width; d["height"] = height; d["rotation"] = rotation; d["z"] = z
        if isStroke, var data = d["data"] as? [String: Any] {
            data["points"] = points
            data["color"] = color
            data["size"] = size
            d["data"] = data
        }
        return d
    }

    /// a copy with a new id (partial erase pieces)
    func copy(newId id: String) -> EdObject {
        var d = json()
        d["id"] = id
        let now = isoNow()
        d["createdAt"] = now
        d["updatedAt"] = now
        var o = EdObject(d)!
        o.version = version + 1
        return o
    }

    mutating func touch() {
        raw["updatedAt"] = isoNow()
        version += 1
    }

    /// a surface-local point in the object's own (unrotated) frame
    func local(_ p: CGPoint) -> CGPoint {
        let dx = Double(p.x) - x, dy = Double(p.y) - y
        if rotation == 0 { return CGPoint(x: dx, y: dy) }
        let r = -rotation * .pi / 180
        return CGPoint(x: dx * cos(r) - dy * sin(r), y: dx * sin(r) + dy * cos(r))
    }

    /// the object's frame on its page
    var transform: CGAffineTransform {
        CGAffineTransform(translationX: x, y: y).rotated(by: rotation * .pi / 180)
    }

    /// bounds on the page (rotation included)
    var pageBounds: CGRect {
        CGRect(x: 0, y: 0, width: width, height: height).applying(transform)
    }

    /// does a circle (page coordinates) touch this stroke?
    func hit(_ c: CGPoint, r: Double) -> Bool {
        guard isStroke else { return false }
        if !pageBounds.insetBy(dx: -r, dy: -r).contains(c) { return false }
        let p = local(c)
        let tol = r + size / 2
        if points.count == 3 { return hypot(Double(p.x) - points[0], Double(p.y) - points[1]) <= tol }
        var i = 3
        while i < points.count {
            if distToSegment(p, CGPoint(x: points[i - 3], y: points[i - 2]), CGPoint(x: points[i], y: points[i + 1])) <= tol { return true }
            i += 3
        }
        return false
    }

    /// partial erase: the pieces left outside the circle (in the stroke's own frame), or nil if untouched
    func split(_ c: CGPoint, r: Double) -> [[Double]]? {
        if !hit(c, r: r) { return nil }
        let p = local(c)
        let tol = r + size * 0.35
        var runs: [[Double]] = []
        var cur: [Double] = []
        var removed = false
        var i = 0
        while i < points.count {
            if hypot(points[i] - Double(p.x), points[i + 1] - Double(p.y)) <= tol {
                removed = true
                if !cur.isEmpty { runs.append(cur) }
                cur = []
            } else {
                cur += [points[i], points[i + 1], points[i + 2]]
            }
            i += 3
        }
        if !cur.isEmpty { runs.append(cur) }
        if !removed { return nil }
        return runs.filter { $0.count >= 6 }
    }
}

func distToSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> Double {
    let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
    let l2 = dx * dx + dy * dy
    var t = l2 == 0 ? 0 : (Double(p.x - a.x) * dx + Double(p.y - a.y) * dy) / l2
    t = max(0, min(1, t))
    return hypot(Double(p.x) - (Double(a.x) + t * dx), Double(p.y) - (Double(a.y) + t * dy))
}

private let idAlphabet = Array("useandom-26T198340PX75pxJACKVERYMINDBUSHWOLF_GQZbfghjklqvwyzrict")
/// 12-character id like the web app's nanoid(12)
func newId() -> String { String((0..<12).map { _ in idAlphabet[Int.random(in: 0..<idAlphabet.count)] }) }

private let isoFormatter: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    f.timeZone = TimeZone(identifier: "UTC")
    return f
}()
func isoNow() -> String { isoFormatter.string(from: Date()) }
let isoParser = isoFormatter
let isoParserPlain: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()

/// The document's items, undo / redo, and saving back to the web app (in small batches).
/// An image of an item the native editor doesn't draw itself yet, made by the web app's own drawing
/// code (so it looks the same). `ox`/`oy`: where the item was when drawn (it can move since).
struct Snap {
    let image: CGImage
    let rect: CGRect
    let ox: Double
    let oy: Double
    /// the item's size when drawn (a resized item is stretched until its new picture arrives)
    let ow: Double
    let oh: Double
    /// the item's turn when drawn (turned natively: the picture turns with it until the new one arrives)
    var orot: Double = 0
    /// an animated picture (GIF): played from its file
    var animated = false
}

/// A tappable link on a PDF page (planner tabs, table of contents, web links).
struct PageLink {
    let rect: CGRect
    let url: String?
    let pageId: String?
}

final class EditorModel {
    let docId: String
    private(set) var objects: [String: EdObject] = [:]
    private(set) var snaps: [String: Snap] = [:]
    var links: [String: [PageLink]] = [:]
    private var undoStack: [[(String, EdObject?, EdObject?)]] = []
    private var redoStack: [[(String, EdObject?, EdObject?)]] = []
    /// steps that aren't item changes (a removed page): undone / redone by their own code
    private var customSteps: [String: (undo: () -> Void, redo: () -> Void)] = [:]

    func pushCustom(undo: @escaping () -> Void, redo: @escaping () -> Void) {
        let key = "__custom:\(UUID().uuidString)"
        customSteps[key] = (undo, redo)
        undoStack.append([(key, nil, nil)])
        redoStack.removeAll()
        onHistory?()
    }
    /// a gesture in progress (erasing, moving): its "before" states, so it becomes one undo step
    private var gesture: [String: EdObject?]? = nil
    private var dirty = Set<String>()
    private var saveTimer: Timer?

    // MARK: the copy on this iPad (EditorDisk.swift)
    /// pages are written to the notebook's own copy as they change
    var diskOn = false
    /// pages not read from the copy yet (they're never written before they're read)
    var pendingOwners = Set<String>()
    /// items deleted since it opened (a page read later doesn't bring them back)
    private var removedIds = Set<String>()
    private var diskDirty = Set<String>()
    private var diskTimer: Timer?

    private func noteDisk(_ owners: Set<String>) {
        guard diskOn, !owners.isEmpty else { return }
        diskDirty.formUnion(owners)
        guard diskTimer == nil else { return }
        diskTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] _ in self?.writeDisk() }
    }

    /// write the changed pages now (also when it closes or the app goes to the background)
    func writeDisk() {
        diskTimer?.invalidate()
        diskTimer = nil
        guard diskOn else { return }
        let ready = diskDirty.subtracting(pendingOwners)
        guard !ready.isEmpty else { return }
        diskDirty.subtract(ready)
        var byOwner: [String: [[String: Any]]] = [:]
        for o in ready { byOwner[o] = [] }
        for o in objects.values where ready.contains(o.ownerId) { byOwner[o.ownerId]?.append(o.json()) }
        NotebookDisk.write(docId, pages: byOwner)
    }

    /// the whole notebook to the copy (it came from the web app in full)
    func writeAllToDisk(pages: [EdPage]) {
        diskOn = true
        var byOwner: [String: [[String: Any]]] = [:]
        for p in pages { byOwner[p.ownerId] = [] }
        for o in objects.values { byOwner[o.ownerId, default: []].append(o.json()) }
        NotebookDisk.writeAll(docId, pages: byOwner)
    }

    /// item pictures saved with the copy (text boxes, pictures, cards) for these pages, if still current
    func restoreSnaps(owners: Set<String>) {
        let items = objects.values.filter { owners.contains($0.ownerId) && !$0.isStroke && $0.type != "shape" && $0.type != "comment" && snaps[$0.id] == nil }
            .compactMap { o -> (String, String)? in (o.raw["updatedAt"] as? String).map { (o.id, $0) } }
        guard !items.isEmpty else { return }
        NotebookDisk.readSnaps(docId, items: items) { [weak self] got in self?.setSnaps(got, fromDisk: true) }
    }

    /// a page read from the copy after it opened
    func addLoaded(_ owner: String, _ list: [[String: Any]]) {
        pendingOwners.remove(owner)
        var changed = false
        for d in list {
            guard let o = EdObject(d), objects[o.id] == nil, !removedIds.contains(o.id) else { continue }
            objects[o.id] = o
            changed = true
        }
        if changed { onChange?([owner]); restoreSnaps(owners: [owner]) }
        // something arrived for it while it was waiting: now it can be written
        if diskDirty.contains(owner) { noteDisk([owner]) }
    }

    /// pages whose items changed (ownerIds)
    var onChange: ((Set<String>) -> Void)?
    /// saves for the web app: objects to store, ids to delete
    var onSave: (([[String: Any]], [String]) -> Void)?
    var onHistory: (() -> Void)?

    /// the same notebook open in another window (Split View): what's written in one shows in the other at once
    static let shared = Notification.Name("OrbitInkShared")
    private var shareToken: NSObjectProtocol?

    init(docId: String, objects list: [[String: Any]]) {
        self.docId = docId
        for d in list { if let o = EdObject(d) { objects[o.id] = o } }
        shareToken = NotificationCenter.default.addObserver(forName: EditorModel.shared, object: nil, queue: .main) { [weak self] n in
            guard let self = self, let u = n.userInfo, u["docId"] as? String == self.docId, (u["from"] as? ObjectIdentifier) != ObjectIdentifier(self) else { return }
            self.applyRemote(put: u["put"] as? [[String: Any]] ?? [], del: u["del"] as? [String] ?? [])
        }
        // leaving the app: the copy on the iPad is written now
        backgroundToken = NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.flush()
            self?.writeDisk()
        }
    }

    private var backgroundToken: NSObjectProtocol?
    deinit {
        if let t = shareToken { NotificationCenter.default.removeObserver(t) }
        if let t = backgroundToken { NotificationCenter.default.removeObserver(t) }
        diskTimer?.invalidate()
    }

    /// changes from your other devices (already stored): shown, not undoable, not saved again
    func applyRemote(put: [[String: Any]], del: [String]) {
        var owners = Set<String>()
        for d in put {
            guard var o = EdObject(d) else { continue }
            // never step back: an item you're moving right now, or one already newer here, keeps its place
            // (an older copy of your own save coming back made pictures jump behind your finger)
            if gesture?[o.id] != nil { continue }
            if let cur = objects[o.id], let lu = cur.raw["updatedAt"] as? String, let ru = d["updatedAt"] as? String, ru <= lu { continue }
            o.version = (objects[o.id]?.version ?? 0) + 1
            if let prev = objects[o.id] { owners.insert(prev.ownerId) }
            objects[o.id] = o
            owners.insert(o.ownerId)
        }
        for id in del { removedIds.insert(id); if let prev = objects.removeValue(forKey: id) { owners.insert(prev.ownerId) } }
        noteDisk(owners)
        if !owners.isEmpty { onChange?(owners) }
    }

    /// item images arrived: show them
    func setSnaps(_ list: [String: (CGImage, CGRect)], animated: Set<String> = [], fromDisk: Bool = false) {
        // kept with the notebook's copy: shown at once next time it opens (still pictures only)
        if diskOn && !fromDisk {
            for (id, (img, rect)) in list where !animated.contains(id) {
                if let stamp = objects[id]?.raw["updatedAt"] as? String { NotebookDisk.writeSnap(docId, id: id, stamp: stamp, image: img, rect: rect) }
            }
        }
        var owners = Set<String>()
        for (id, (img, rect)) in list {
            guard var o = objects[id] else { continue }
            snaps[id] = Snap(image: img, rect: rect, ox: o.x, oy: o.y, ow: max(1, o.width), oh: max(1, o.height), orot: o.rotation, animated: animated.contains(id))
            o.version += 1 // rebuild its layer
            objects[id] = o
            owners.insert(o.ownerId)
        }
        if !owners.isEmpty { onChange?(owners) }
    }

    /// rebuild these items' layers (e.g. a GIF's frames arrived)
    func redraw(_ ids: [String]) {
        var owners = Set<String>()
        for id in ids { guard var o = objects[id] else { continue }; o.version += 1; objects[id] = o; owners.insert(o.ownerId) }
        if !owners.isEmpty { onChange?(owners) }
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    func on(_ ownerId: String) -> [EdObject] {
        objects.values.filter { $0.ownerId == ownerId }.sorted { $0.z < $1.z }
    }

    func nextZ(_ ownerId: String) -> Double {
        (objects.values.filter { $0.ownerId == ownerId }.map { $0.z }.max() ?? 0) + 1
    }

    /// count of items on a page this editor doesn't draw (text, pictures…)
    func hiddenCount(_ ownerId: String) -> Int {
        objects.values.filter { $0.ownerId == ownerId && !$0.isStroke && $0.type != "shape" && $0.type != "comment" }.count
    }

    private func set(_ id: String, _ o: EdObject?, owners: inout Set<String>) {
        if let prev = objects[id] { owners.insert(prev.ownerId) }
        if var o = o {
            // always a newer version than what's drawn: a drag rebuilds each step from the item as it was at
            // the start (same version + 1 every time), and the page then kept the first step's drawing —
            // the selection frame followed your finger but the picture didn't
            if let prev = objects[id], o.version <= prev.version { o.version = prev.version + 1 }
            objects[id] = o
            owners.insert(o.ownerId)
        } else { objects.removeValue(forKey: id); removedIds.insert(id) }
        dirty.insert(id)
        noteDisk(owners)
    }

    /// one undoable step (nil = delete)
    func commit(_ changes: [(String, EdObject?)]) {
        if changes.isEmpty { return }
        var owners = Set<String>()
        var entry: [(String, EdObject?, EdObject?)] = []
        for (id, after) in changes {
            entry.append((id, objects[id], after))
            set(id, after, owners: &owners)
        }
        undoStack.append(entry)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
        finish(owners)
    }

    func beginGesture() { gesture = [:] }

    /// a change during a gesture: shown now, undone together with the rest of the gesture
    func live(_ changes: [(String, EdObject?)]) {
        if gesture == nil { gesture = [:] }
        var owners = Set<String>()
        for (id, after) in changes {
            if gesture![id] == nil { gesture![id] = .some(objects[id]) }
            set(id, after, owners: &owners)
        }
        onChange?(owners)
    }

    func endGesture() {
        guard let g = gesture else { return }
        gesture = nil
        var entry: [(String, EdObject?, EdObject?)] = []
        for (id, before) in g {
            let after = objects[id]
            if before == nil && after == nil { continue }
            entry.append((id, before, after))
        }
        if entry.isEmpty { return }
        undoStack.append(entry)
        redoStack.removeAll()
        finish([])
    }

    func undo() {
        guard let e = undoStack.popLast() else { return }
        if let k = e.first?.0, let c = customSteps[k] { c.undo(); redoStack.append(e); onHistory?(); return }
        var owners = Set<String>()
        for (id, before, _) in e.reversed() { set(id, before.map { var o = $0; o.touch(); return o }, owners: &owners) }
        redoStack.append(e)
        finish(owners)
    }

    func redo() {
        guard let e = redoStack.popLast() else { return }
        if let k = e.first?.0, let c = customSteps[k] { c.redo(); undoStack.append(e); onHistory?(); return }
        var owners = Set<String>()
        for (id, _, after) in e { set(id, after.map { var o = $0; o.touch(); return o }, owners: &owners) }
        undoStack.append(e)
        finish(owners)
    }

    private func finish(_ owners: Set<String>) {
        if !owners.isEmpty { onChange?(owners) }
        onHistory?()
        scheduleSave()
    }

    private func scheduleSave() {
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in self?.flush() }
    }

    /// send what changed to the web app (it stores it and syncs it)
    func flush() {
        saveTimer?.invalidate()
        saveTimer = nil
        if dirty.isEmpty { return }
        var puts: [[String: Any]] = []
        var dels: [String] = []
        for id in dirty {
            if let o = objects[id] { puts.append(o.json()) } else { dels.append(id) }
        }
        dirty.removeAll()
        onSave?(puts, dels)
        // other windows with this notebook open: the changes, stamped now (so they count as newer there)
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let now = fmt.string(from: Date())
        let stamped = puts.map { d -> [String: Any] in var d = d; d["updatedAt"] = now; return d }
        NotificationCenter.default.post(name: EditorModel.shared, object: nil, userInfo: ["docId": docId, "from": ObjectIdentifier(self), "put": stamped, "del": dels])
    }
}

// MARK: changing items (selection tools)

extension EdObject {
    mutating func setData(_ key: String, _ value: Any?) {
        var d = raw["data"] as? [String: Any] ?? [:]
        d[key] = value
        raw["data"] = d
    }

    /// resized by `s` about the point `a` (page units) — same rules as the classic editor's resize
    func scaled(_ s: Double, about a: CGPoint) -> EdObject {
        var o = self
        o.x = Double(a.x) + (x - Double(a.x)) * s
        o.y = Double(a.y) + (y - Double(a.y)) * s
        o.width = max(8, width * s)
        o.height = max(8, height * s)
        if isStroke {
            o.points = points.enumerated().map { i, v in i % 3 == 2 ? v : v * s }
            o.size = size * s
            o.setData("size", o.size)
        } else if type == "shape", let pts = (raw["data"] as? [String: Any])?["points"] as? [Any] {
            o.setData("points", pts.map { num($0) * s })
        } else if type == "text" {
            // letters grow with the box (like a picture), then it's as tall as its lines need
            o.width = max(40, width * s)
            o.setData("fontSize", max(4, num((raw["data"] as? [String: Any])?["fontSize"], 16) * s))
            o.height = TextDraw.fitHeight(o)
        }
        o.touch()
        return o
    }

    /// stretched by `sx` across and `sy` down about the point `a` (a lasso group pulled by an edge tab)
    func stretched(_ sx: Double, _ sy: Double, about a: CGPoint) -> EdObject {
        var o = self
        o.x = Double(a.x) + (x - Double(a.x)) * sx
        o.y = Double(a.y) + (y - Double(a.y)) * sy
        if isStroke {
            // points are in the stroke's own (possibly turned) frame: stretch them along the page's axes
            let r = rotation * .pi / 180, c = cos(r), sn = sin(r)
            o.points = stride(from: 0, to: points.count, by: 3).flatMap { i -> [Double] in
                let px = points[i], py = points[i + 1]
                // to page directions, stretch, back
                let gx = (px * c - py * sn) * sx, gy = (px * sn + py * c) * sy
                return [gx * c + gy * sn, -gx * sn + gy * c, points[i + 2]]
            }
            o.width = max(1, width * sx)
            o.height = max(1, height * sy)
        } else {
            o.width = max(8, width * sx)
            if type != "text" { o.height = max(8, height * sy) } else { o.height = TextDraw.fitHeight(o) }
            if type == "shape", let pts = (raw["data"] as? [String: Any])?["points"] as? [Any] {
                o.setData("points", pts.enumerated().map { i, v in num(v) * (i % 2 == 0 ? sx : sy) })
            }
        }
        o.touch()
        return o
    }

    /// turned by `deg` degrees about the point `c`
    func rotated(_ deg: Double, about c: CGPoint) -> EdObject {
        var o = self
        let r = deg * .pi / 180
        let dx = x - Double(c.x), dy = y - Double(c.y)
        o.x = Double(c.x) + dx * cos(r) - dy * sin(r)
        o.y = Double(c.y) + dx * sin(r) + dy * cos(r)
        o.rotation = (rotation + deg).truncatingRemainder(dividingBy: 360)
        o.touch()
        return o
    }

    func moved(_ dx: Double, _ dy: Double) -> EdObject {
        var o = self
        o.x += dx
        o.y += dy
        o.touch()
        return o
    }

    /// new colour: ink, a shape's line, a text's letters
    func recoloured(_ c: String) -> EdObject {
        var o = self
        if isStroke { o.color = c } else if type == "shape" {
            let d = raw["data"] as? [String: Any] ?? [:]
            if !((d["stroke"] as? String ?? "").isEmpty) { o.setData("stroke", c) }
            if !((d["fill"] as? String ?? "").isEmpty) { o.setData("fill", c) }
        } else if type == "text" { o.setData("color", c) } else { return self }
        o.touch()
        return o
    }

    /// ink of a new thickness (the lasso's Size, like Notability); the box grows / shrinks with it
    func withInkSize(_ v: Double) -> EdObject {
        guard isStroke else { return self }
        var o = self
        let d = max(0.3, min(60, v)) - size
        o.size = max(0.3, min(60, v))
        o.x -= d; o.y -= d; o.width += 2 * d; o.height += 2 * d
        var pts = o.points
        var i = 0
        while i + 1 < pts.count { pts[i] += d; pts[i + 1] += d; i += 3 }
        o.points = pts
        o.touch()
        return o
    }

    func grouped(_ gid: String?) -> EdObject {
        var o = self
        o.raw["groupId"] = gid
        if gid == nil { o.raw.removeValue(forKey: "groupId") }
        o.touch()
        return o
    }

    /// a copy on another page (or the same), shifted
    func pasted(owner: String, dx: Double, dy: Double, z: Double, group: String?) -> EdObject {
        var d = json()
        let now = isoNow()
        d["id"] = newId()
        d["ownerId"] = owner
        d["x"] = x + dx
        d["y"] = y + dy
        d["z"] = z
        d["createdAt"] = now
        d["updatedAt"] = now
        if let g = group { d["groupId"] = g } else { d.removeValue(forKey: "groupId") }
        return EdObject(d)!
    }
}

extension EdObject {
    /// a copy with its `data` changed (text, shapes…)
    func updatingData(_ f: (inout [String: Any]) -> Void) -> EdObject {
        var o = self
        var d = raw["data"] as? [String: Any] ?? [:]
        f(&d)
        o.raw["data"] = d
        if o.isStroke {
            o.color = d["color"] as? String ?? o.color
            o.size = num(d["size"], o.size)
        }
        o.touch()
        return o
    }

    var data: [String: Any] { raw["data"] as? [String: Any] ?? [:] }
}
