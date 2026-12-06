import Foundation
import UIKit

/// The editor's own copy of each notebook on this iPad (like GoodNotes): a folder per notebook with one file
/// of items per page. Opening reads the pages on screen straight from here, and the rest a moment later —
/// the web app doesn't read, convert and send every stroke. The web app's database stays the main copy
/// (sync, backups); when it changed elsewhere the web app sends everything again and the copy is rewritten.
enum NotebookDisk {
    /// one line: every read and write in order (a notebook reopened at once reads what was just written)
    static let queue = DispatchQueue(label: "orbit.notebook-disk", qos: .userInitiated)

    static var root: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Orbit Notebooks", isDirectory: true)
    }

    static func safe(_ s: String) -> String {
        String(s.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" })
    }

    static func folder(_ docId: String) -> URL { root.appendingPathComponent(safe(docId), isDirectory: true) }
    private static func index(_ docId: String) -> URL { folder(docId).appendingPathComponent("index.json") }
    private static func file(_ docId: String, _ ownerId: String) -> URL {
        let page = ownerId.split(separator: ":", maxSplits: 1).last.map(String.init) ?? ownerId
        return folder(docId).appendingPathComponent("pages", isDirectory: true).appendingPathComponent(safe(page) + ".json")
    }

    /// a complete copy is here (the index is written last)
    static func has(_ docId: String) -> Bool {
        queue.sync { FileManager.default.fileExists(atPath: index(docId).path) }
    }

    /// these pages' items, read now (after any writes still going)
    static func read(_ docId: String, owners: [String]) -> [String: [[String: Any]]] {
        queue.sync { owners.reduce(into: [String: [[String: Any]]]()) { $0[$1] = readNow(docId, $1) } }
    }

    private static func readNow(_ docId: String, _ ownerId: String) -> [[String: Any]] {
        guard let data = try? Data(contentsOf: file(docId, ownerId)),
              let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        return list
    }

    /// the other pages, one by one in this order, handed back on the main thread
    static func readLater(_ docId: String, owners: [String], each: @escaping (String, [[String: Any]]) -> Void) {
        for o in owners {
            queue.async {
                let list = readNow(docId, o)
                DispatchQueue.main.async { each(o, list) }
            }
        }
    }

    /// these pages' items now (a page's whole list each time)
    static func write(_ docId: String, pages: [String: [[String: Any]]]) {
        guard !pages.isEmpty else { return }
        queue.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: folder(docId).appendingPathComponent("pages", isDirectory: true), withIntermediateDirectories: true)
            for (owner, list) in pages {
                let url = file(docId, owner)
                if list.isEmpty { try? fm.removeItem(at: url); continue }
                guard JSONSerialization.isValidJSONObject(list), let data = try? JSONSerialization.data(withJSONObject: list) else { continue }
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    /// the whole notebook again (the web app sent everything): old pages go, the index last
    static func writeAll(_ docId: String, pages: [String: [[String: Any]]]) {
        queue.async { try? FileManager.default.removeItem(at: folder(docId)) }
        write(docId, pages: pages)
        queue.async {
            try? FileManager.default.createDirectory(at: folder(docId), withIntermediateDirectories: true)
            let d: [String: Any] = ["v": 1, "savedAt": Date().timeIntervalSince1970]
            if let data = try? JSONSerialization.data(withJSONObject: d) { try? data.write(to: index(docId), options: .atomic) }
        }
    }

    // MARK: item pictures (text boxes, pictures, cards drawn by the web app), kept until the item changes

    private static func snapURL(_ docId: String, _ id: String, _ ext: String) -> URL {
        folder(docId).appendingPathComponent("snaps", isDirectory: true).appendingPathComponent(safe(id) + "." + ext)
    }

    static func writeSnap(_ docId: String, id: String, stamp: String, image: CGImage, rect: CGRect) {
        queue.async {
            guard FileManager.default.fileExists(atPath: folder(docId).path) else { return }
            try? FileManager.default.createDirectory(at: folder(docId).appendingPathComponent("snaps", isDirectory: true), withIntermediateDirectories: true)
            guard let png = UIImage(cgImage: image).pngData() else { return }
            let meta: [String: Any] = ["stamp": stamp, "x": rect.minX, "y": rect.minY, "w": rect.width, "h": rect.height]
            guard let m = try? JSONSerialization.data(withJSONObject: meta) else { return }
            try? png.write(to: snapURL(docId, id, "png"), options: .atomic)
            try? m.write(to: snapURL(docId, id, "json"), options: .atomic)
        }
    }

    /// the saved pictures of these items (id, updatedAt) that are still current, handed back on the main thread
    static func readSnaps(_ docId: String, items: [(String, String)], done: @escaping ([String: (CGImage, CGRect)]) -> Void) {
        queue.async {
            var out: [String: (CGImage, CGRect)] = [:]
            for (id, stamp) in items {
                guard let md = try? Data(contentsOf: snapURL(docId, id, "json")),
                      let m = (try? JSONSerialization.jsonObject(with: md)) as? [String: Any],
                      m["stamp"] as? String == stamp,
                      let pd = try? Data(contentsOf: snapURL(docId, id, "png")),
                      let img = UIImage(data: pd)?.cgImage else { continue }
                func n(_ k: String) -> CGFloat { CGFloat((m[k] as? NSNumber)?.doubleValue ?? 0) }
                out[id] = (img, CGRect(x: n("x"), y: n("y"), width: n("w"), height: n("h")))
            }
            guard !out.isEmpty else { return }
            DispatchQueue.main.async { done(out) }
        }
    }

    /// a notebook deleted for good
    static func remove(_ docId: String) {
        queue.async { try? FileManager.default.removeItem(at: folder(docId)) }
    }
}

extension EditorModel {
    /// the pages to read first: the one it opens on and two either side
    static func nearFirst(_ pages: [EdPage], start: String?) -> [String] {
        let i = start.flatMap { s in pages.firstIndex { $0.id == s } } ?? 0
        return pages.indices.sorted { abs($0 - i) < abs($1 - i) }.map { pages[$0].ownerId }
    }
}

extension EditorViewController {
    /// a new editor: like GoodNotes, straight from the notebook's own copy on this iPad (the pages on screen now,
    /// the rest just after), or from what the web app sent. nil: no copy here yet (the web app sends everything).
    static func make(_ cfg: EditorConfig, sent: [[String: Any]], fromDisk: Bool, writeDisk: Bool) -> EditorViewController? {
        var objects = sent
        var later: [String] = []
        var order: [String] = []
        if fromDisk {
            guard NotebookDisk.has(cfg.docId) else { return nil }
            order = EditorModel.nearFirst(cfg.pages, start: cfg.startPageId)
            later = Array(order.dropFirst(3))
            objects = NotebookDisk.read(cfg.docId, owners: Array(order.prefix(3))).values.flatMap { $0 }
        }
        let vc = EditorViewController(config: cfg, objects: objects)
        if fromDisk {
            vc.model.diskOn = true
            vc.model.pendingOwners = Set(later)
            // their pictures (text boxes, pictures, cards) straight away too
            vc.model.restoreSnaps(owners: Set(order.prefix(3)))
            NotebookDisk.readLater(cfg.docId, owners: later) { [weak vc] owner, list in vc?.model.addLoaded(owner, list) }
        } else if writeDisk {
            vc.model.writeAllToDisk(pages: cfg.pages)
        }
        return vc
    }
}
