import Foundation
import CoreGraphics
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
    /// the PDF page it came from, for Contents (a turned page is a copy in a file of its own)
    let contentsFile: String?
    let contentsIndex: Int

    init?(_ d: [String: Any], docId: String) {
        guard let id = d["id"] as? String else { return nil }
        self.id = id
        // a whiteboard's single canvas: its items belong to the board itself
        ownerId = (d["owner"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "\(docId):\(id)"
        width = num(d["width"], 595)
        height = num(d["height"], 842)
        kind = d["kind"] as? String ?? "template"
        template = d["template"] as? String ?? "blank"
        fileId = d["fileId"] as? String
        pdfIndex = Int(num(d["index"], 0))
        flagged = d["flagged"] as? Bool ?? false
        let from = d["from"] as? [String: Any]
        contentsFile = from?["fileId"] as? String ?? fileId
        contentsIndex = from == nil ? pdfIndex : Int(num(from?["index"], 0))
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
        if type == "stroke", var data = d["data"] as? [String: Any] {
            tool = InkTool(rawValue: data["tool"] as? String ?? "pen") ?? .pen
            color = data["color"] as? String ?? "#1d1d1f"
            size = num(data["size"], 2)
            opacity = num(data["opacity"], Ink.preset(tool).opacity)
            points = EdObject.numbers(data["points"])
            pressure = data["pressure"] as? Bool ?? false
            // kept once, as plain numbers (json() writes them back): the JSON's own copy took five times the memory
            data["points"] = nil
            raw["data"] = data
        }
    }

    /// a JSON list of numbers
    static func numbers(_ v: Any?) -> [Double] {
        if let list = v as? [NSNumber] { return list.map { $0.doubleValue } }
        return (v as? [Any])?.map { num($0) } ?? []
    }

    /// the web app's items, read (a full notebook takes a moment: not on the main thread)
    static func read(_ list: [[String: Any]]) -> [EdObject] { list.compactMap { EdObject($0) } }

    var isStroke: Bool { type == "stroke" }
    /// when it was written (epoch ms), for recording playback
    var createdMs: Double {
        guard let s = raw["createdAt"] as? String, let d = isoParser.date(from: s) ?? isoParserPlain.date(from: s) else { return 0 }
        return d.timeIntervalSince1970 * 1000
    }
    var locked: Bool {
        if raw["locked"] as? Bool ?? false { return true }
        if EdObject.lockedLayers.isEmpty { return false }
        let doc = String(ownerId.prefix { $0 != ":" })
        return EdObject.lockedLayers[doc]?.contains(layer) ?? false
    }
    /// its layer ("" = the first)
    var layer: String { (raw["data"] as? [String: Any])?["layer"] as? String ?? "" }
    /// layers locked in the Layers panel: their items can't be changed. Each notebook its own: one loaded ahead (or
    /// open in the other window) used to unlock the layers of the one you're writing in
    static var lockedLayers: [String: Set<String>] = [:]
    var groupId: String? { raw["groupId"] as? String }

    static func newStroke(ownerId: String, z: Double, abs: [Double], tool: InkTool, color: String, size: Double, pressure: Bool) -> EdObject {
        let g = Ink.geometry(abs, size: size)
        // a thousandth of a point is far finer than any screen: the full 17 digits only made notebooks slower to open
        // and sync (two and a half times the text)
        let points: [Double] = g.points.map { (v: Double) -> Double in (v * 1000).rounded() / 1000 }
        let now = isoNow()
        let d: [String: Any] = [
            "id": newId(), "ownerId": ownerId, "type": "stroke",
            "x": g.x, "y": g.y, "width": g.width, "height": g.height,
            "rotation": 0, "z": z, "locked": false,
            "data": ["tool": tool.rawValue, "color": color, "size": size, "opacity": Ink.preset(tool).opacity, "points": points, "pressure": pressure],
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
/// (moving a big selection asks this for every item at once: the same millisecond is written out once)
private var isoLast: (ms: Int64, text: String) = (0, "")
func isoNow() -> String {
    let now = Date()
    guard Thread.isMainThread else { return isoFormatter.string(from: now) }
    let ms = Int64(now.timeIntervalSince1970 * 1000)
    if ms != isoLast.ms { isoLast = (ms, isoFormatter.string(from: now)) }
    return isoLast.text
}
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
    /// (changed only through `store` and `forget`, which keep each page's list right)
    private(set) var objects: [String: EdObject] = [:]
    /// the ids on each page: finding a page's items used to look through the whole notebook
    private var idsOn: [String: Set<String>] = [:]
    /// pages' items in drawing order, as last asked for (the eraser asks on every move, for three pages); gone when
    /// anything on the page changes
    private var listed: [String: [EdObject]] = [:]
    private(set) var snaps: [String: Snap] = [:]
    var links: [String: [PageLink]] = [:]
    private var undoStack: [[(String, EdObject?, EdObject?)]] = []
    private var redoStack: [[(String, EdObject?, EdObject?)]] = []
    /// steps that aren't item changes (a removed page): undone / redone by their own code
    private var customSteps: [String: (undo: () -> Void, redo: () -> Void)] = [:]

    @discardableResult func pushCustom(undo: @escaping () -> Void, redo: @escaping () -> Void) -> String {
        let key = "__custom:\(UUID().uuidString)"
        customSteps[key] = (undo, redo)
        undoStack.append([(key, nil, nil)])
        redoStack.removeAll()
        onHistory?()
        return key
    }
    /// undo that one step (a message's Undo), even if something was written since
    func undoCustom(_ key: String) {
        if readOnly { return }
        if let hold = holdHistory, hold({ [weak self] in self?.undoCustom(key) }) { return }
        guard let i = undoStack.lastIndex(where: { $0.first?.0 == key }), let c = customSteps[key] else { return }
        let e = undoStack.remove(at: i)
        c.undo()
        redoStack.append(e)
        onHistory?()
    }
    /// a gesture in progress (erasing, moving): its "before" states, so it becomes one undo step
    private var gesture: [String: EdObject?]? = nil
    private var dirty = Set<String>()
    private var saveTimer: Timer?

    /// pages whose items changed (ownerIds)
    var onChange: ((Set<String>) -> Void)?
    /// saves for the web app: objects to store, ids to delete
    var onSave: (([[String: Any]], [String]) -> Void)?
    var onHistory: (() -> Void)?
    /// a plan ended and this notebook wasn't chosen: nothing on its pages can be changed (EditorReading.swift).
    /// Saving what was written before, and changes from other devices, go on
    var readOnly = false
    var onRefused: (() -> Void)?

    /// the same notebook open in another window (Split View): what's written in one shows in the other at once
    static let shared = Notification.Name("OrbitInkShared")
    private var shareToken: NSObjectProtocol?

    init(docId: String, objects list: [EdObject]) {
        self.docId = docId
        objects.reserveCapacity(list.count)
        for o in list { store(o) }
        shareToken = NotificationCenter.default.addObserver(forName: EditorModel.shared, object: nil, queue: .main) { [weak self] n in
            guard let self = self, let u = n.userInfo, u["docId"] as? String == self.docId, (u["from"] as? ObjectIdentifier) != ObjectIdentifier(self) else { return }
            self.applyRemote(put: u["put"] as? [[String: Any]] ?? [], del: u["del"] as? [String] ?? [])
        }
    }

    private func store(_ o: EdObject) {
        if let prev = objects[o.id], prev.ownerId != o.ownerId { forget(o.id) }
        objects[o.id] = o
        idsOn[o.ownerId, default: []].insert(o.id)
        listed[o.ownerId] = nil
    }

    @discardableResult private func forget(_ id: String) -> EdObject? {
        guard let prev = objects.removeValue(forKey: id) else { return nil }
        idsOn[prev.ownerId]?.remove(id)
        listed[prev.ownerId] = nil
        return prev
    }

    /// a page's items, in no order
    private func items(_ ownerId: String) -> [EdObject] {
        guard let ids = idsOn[ownerId] else { return [] }
        return ids.compactMap { objects[$0] }
    }

    deinit { if let t = shareToken { NotificationCenter.default.removeObserver(t) } }

    /// changes from your other devices (already stored): shown, not undoable, not saved again
    func applyRemote(put: [[String: Any]], del: [String]) {
        var owners = Set<String>()
        for d in put {
            guard var o = EdObject(d) else { continue }
            // ink whose words are open: it changes behind the words, never beside them
            if o.id == standIn { continue }
            if let a = away[o.id] {
                let lu = a.raw["updatedAt"] as? String ?? "", ru = d["updatedAt"] as? String ?? ""
                if ru > lu { away[o.id] = o }
                continue
            }
            // never step back: an item you're moving right now, or one already newer here, keeps its place
            // (an older copy of your own save coming back made pictures jump behind your finger)
            if gesture?[o.id] != nil { continue }
            if let cur = objects[o.id], let lu = cur.raw["updatedAt"] as? String, let ru = d["updatedAt"] as? String, ru <= lu { continue }
            o.version = (objects[o.id]?.version ?? 0) + 1
            if let prev = objects[o.id] { owners.insert(prev.ownerId) }
            store(o)
            owners.insert(o.ownerId)
        }
        for id in del {
            away.removeValue(forKey: id)
            if let prev = forget(id) { owners.insert(prev.ownerId) }
        }
        if !owners.isEmpty { onChange?(owners) }
    }

    /// item images arrived: show them
    func setSnaps(_ list: [String: (CGImage, CGRect)], animated: Set<String> = []) {
        var owners = Set<String>()
        for (id, (img, rect)) in list {
            guard var o = objects[id] else { continue }
            snaps[id] = Snap(image: img, rect: rect, ox: o.x, oy: o.y, ow: max(1, o.width), oh: max(1, o.height), orot: o.rotation, animated: animated.contains(id))
            o.version += 1 // rebuild its layer
            store(o)
            owners.insert(o.ownerId)
        }
        if !owners.isEmpty { onChange?(owners) }
    }

    /// rebuild these items' layers (e.g. a GIF's frames arrived)
    func redraw(_ ids: [String]) {
        var owners = Set<String>()
        for id in ids { guard var o = objects[id] else { continue }; o.version += 1; store(o); owners.insert(o.ownerId) }
        if !owners.isEmpty { onChange?(owners) }
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var undoCount: Int { undoStack.count }
    var canRedo: Bool { !redoStack.isEmpty }

    // ---- layers (Layers panel): hidden ones aren't drawn or touched; higher layers draw on top
    private(set) var layerOrder: [String: Int] = [:]
    var hiddenLayers = Set<String>() { didSet { listed = [:] } }
    /// new items go on this layer
    var currentLayer = ""

    func applyLayers(_ list: [[String: Any]]) {
        listed = [:]
        layerOrder = [:]
        hiddenLayers = []
        var locked = Set<String>()
        for (i, l) in list.enumerated() {
            let id = l["id"] as? String ?? ""
            layerOrder[id] = i + 1
            if l["hidden"] as? Bool == true { hiddenLayers.insert(id) }
            if l["locked"] as? Bool == true { locked.insert(id) }
        }
        EdObject.lockedLayers[docId] = locked.isEmpty ? nil : locked
        if !currentLayer.isEmpty && layerOrder[currentLayer] == nil { currentLayer = "" }
    }

    /// a page's items, the lowest first
    func on(_ ownerId: String) -> [EdObject] {
        if let l = listed[ownerId] { return l }
        var l = items(ownerId)
        // no layers (most notebooks): the quick way, as before layers — the eraser asks this on every move
        if layerOrder.count <= 1 && hiddenLayers.isEmpty {
            l.sort { $0.z < $1.z }
        } else {
            l = l.filter { !hiddenLayers.contains($0.layer) }.sorted {
                let a = layerOrder[$0.layer] ?? 0, b = layerOrder[$1.layer] ?? 0
                return a != b ? a < b : $0.z < $1.z
            }
        }
        // the pages around you only (a search or the page list asks for every page once)
        if listed.count >= 12 { listed.removeAll(keepingCapacity: true) }
        listed[ownerId] = l
        return l
    }

    /// a new item goes on the current layer
    private func onLayer(_ id: String, _ o: EdObject?) -> EdObject? {
        guard !currentLayer.isEmpty, objects[id] == nil, var n = o, n.data["layer"] == nil else { return o }
        n.setData("layer", currentLayer)
        return n
    }

    func nextZ(_ ownerId: String) -> Double {
        (items(ownerId).map { $0.z }.max() ?? 0) + 1
    }

    /// count of items on a page this editor doesn't draw (text, pictures…)
    func hiddenCount(_ ownerId: String) -> Int {
        items(ownerId).filter { !$0.isStroke && $0.type != "shape" && $0.type != "comment" }.count
    }

    private func set(_ id: String, _ o: EdObject?, owners: inout Set<String>) {
        if let prev = objects[id] { owners.insert(prev.ownerId) }
        if var o = o {
            // always a newer version than what's drawn: a drag rebuilds each step from the item as it was at
            // the start (same version + 1 every time), and the page then kept the first step's drawing —
            // the selection frame followed your finger but the picture didn't
            if let prev = objects[id], o.version <= prev.version { o.version = prev.version + 1 }
            store(o)
            owners.insert(o.ownerId)
        } else { forget(id) }
        dirty.insert(id)
    }

    /// one undoable step (nil = delete)
    func commit(_ list: [(String, EdObject?)]) {
        if readOnly { if !list.isEmpty { onRefused?() }; return }
        let changes = notOpenWords(list)
        if changes.isEmpty { return }
        var owners = Set<String>()
        var entry: [(String, EdObject?, EdObject?)] = []
        for (id, after0) in changes {
            let after = onLayer(id, after0)
            entry.append((id, objects[id], after))
            set(id, after, owners: &owners)
        }
        undoStack.append(entry)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
        finish(owners)
    }

    /// shown only: not saved, not an undo step (typed handwriting while its words are open; the saved page keeps the ink)
    func swapQuietly(put: [EdObject], del: [String]) {
        var owners = Set<String>()
        for id in del { if let o = forget(id) { owners.insert(o.ownerId) } }
        for var o in put {
            o.version = max(o.version, objects[o.id]?.version ?? 0) + 1
            store(o)
            owners.insert(o.ownerId)
        }
        if !owners.isEmpty { onChange?(owners) }
    }

    // typed handwriting with its words open: the box you type in stands in for the ink. For the saved page nothing
    // has happened yet (the ink that's away is saved as it is, the box never), so a crash or a closed window loses nothing
    private(set) var standIn: String?
    private var away: [String: EdObject] = [:]

    func openWords(_ box: EdObject, for ink: [EdObject]) {
        closeWords()
        for o in ink { away[o.id] = o }
        standIn = box.id
        swapQuietly(put: [box], del: ink.map { $0.id })
    }

    /// the ink back in place of the box
    func closeWords() {
        guard let id = standIn else { return }
        let back: [EdObject] = Array(away.values)
        standIn = nil
        away = [:]
        swapQuietly(put: back, del: [id])
    }

    /// everything on the pages, as it should be saved
    var forSaving: [EdObject] {
        let shown: [EdObject] = objects.values.filter { $0.id != standIn }
        return shown + Array(away.values)
    }

    /// the box and the ink behind it change only by closing the words (no step in Undo may bring one back alone)
    private func notOpenWords(_ list: [(String, EdObject?)]) -> [(String, EdObject?)] {
        guard let box = standIn else { return list }
        return list.filter { (c: (String, EdObject?)) -> Bool in c.0 != box && away[c.0] == nil }
    }

    /// these are stored again as they are here (or removed, if they aren't here)
    func saveAgain(_ ids: [String]) {
        for id in ids {
            if var o = objects[id] { o.touch(); objects[id] = o }
            dirty.insert(id)
        }
        scheduleSave()
    }

    /// asked before Undo and Redo: true = not now (`again` is called when it can be done)
    var holdHistory: ((_ again: @escaping () -> Void) -> Bool)?

    func beginGesture() { gesture = [:] }

    /// a change during a gesture: shown now, undone together with the rest of the gesture
    func live(_ list: [(String, EdObject?)]) {
        if readOnly { return }
        let changes = notOpenWords(list)
        if changes.isEmpty { return }
        if gesture == nil { gesture = [:] }
        var owners = Set<String>()
        for (id, after0) in changes {
            let after = onLayer(id, after0)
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
        if readOnly { return }
        if let hold = holdHistory, hold({ [weak self] in self?.undo() }) { return }
        guard let e = undoStack.popLast() else { return }
        if let k = e.first?.0, let c = customSteps[k] { c.undo(); redoStack.append(e); onHistory?(); return }
        var owners = Set<String>()
        for (id, before, _) in e.reversed() { set(id, before.map { var o = $0; o.touch(); return o }, owners: &owners) }
        redoStack.append(e)
        finish(owners)
    }

    func redo() {
        if readOnly { return }
        if let hold = holdHistory, hold({ [weak self] in self?.redo() }) { return }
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

    /// saved as it is now, though it's still being changed here (not an undo step, nothing redrawn)
    func saveAside(_ o: EdObject) { onSave?([o.json()], []) }

    /// send what changed to the web app (it stores it and syncs it)
    func flush() {
        saveTimer?.invalidate()
        saveTimer = nil
        if dirty.isEmpty { return }
        var puts: [[String: Any]] = []
        var dels: [String] = []
        for id in dirty {
            if id == standIn { continue }
            if let o = objects[id] ?? away[id] { puts.append(o.json()) } else { dels.append(id) }
        }
        dirty.removeAll()
        if puts.isEmpty && dels.isEmpty { return }
        onSave?(puts, dels)
        // other windows with this notebook open: the changes, stamped now (so they count as newer there)
        let now = isoNow()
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
        // (ink as small as it's drawn: a tone mark isn't 8 wide)
        let least = isStroke ? 0.5 : 8.0
        o.width = max(least, width * s)
        o.height = max(least, height * s)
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
    /// (`ink`: how much the lines' thickness changes — with a corner, small writing gets thin lines too)
    func stretched(_ sx: Double, _ sy: Double, about a: CGPoint, ink: Double = 1) -> EdObject {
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
            o.width = max(0.5, width * sx)
            o.height = max(0.5, height * sy)
            if ink != 1 {
                o.size = max(0.05, size * ink)
                o.setData("size", o.size)
            }
        } else {
            o.width = max(min(8, width), 2, width * sx)
            if type != "text" { o.height = max(min(2, height), height * sy) } else { o.height = TextDraw.fitHeight(o) }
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
