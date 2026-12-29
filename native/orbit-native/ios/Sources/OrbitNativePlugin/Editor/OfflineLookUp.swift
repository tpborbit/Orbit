import UIKit
import Network
import SQLite3
#if canImport(Translation)
import Translation
#endif

// MARK: Look Up without internet: Wikipedia packs kept on the iPad, and the iPad's own translator and dictionaries.
// A pack is made by tools/offline-packs/build.py: an SQLite file with the first paragraphs of each article.

/// is there internet right now?
enum OrbitNet {
    private static let monitor: NWPathMonitor = {
        let m = NWPathMonitor()
        m.pathUpdateHandler = { p in
            let up = p.status != .unsatisfied
            DispatchQueue.main.async { online = up }
        }
        m.start(queue: DispatchQueue(label: "samut.net"))
        return m
    }()
    /// (main thread)
    private(set) static var online = true
    /// the self-test looks up as if there were none
    static var pretendOffline = false
    static var isOnline: Bool { online && !pretendOffline }
    static func start() { _ = monitor }
}

struct WikiPack {
    let id: String
    let lang: String
    let name: String
    let about: String
    let mb: Int
    /// changes when a newer one is made
    let version: Int
    /// inside the app, nothing to download
    var inside = false

    static let all: [WikiPack] = [
        WikiPack(id: "en-medicine", lang: "en", name: "Medicine & pharmacy", about: "72,000 articles: drugs, diseases, anatomy. English", mb: 28, version: 1, inside: true),
        WikiPack(id: "en-all", lang: "en", name: "All topics", about: "1.2 million of the most read English articles", mb: 440, version: 1),
        WikiPack(id: "th-all", lang: "th", name: "วิกิพีเดียภาษาไทย", about: "The Thai Wikipedia, 187,000 articles", mb: 92, version: 1),
    ]
    var url: URL { URL(string: "https://github.com/tpborbit/Orbit/releases/download/offline-packs-\(version)/\(id).samutpack")! }
}

struct WikiFound {
    let title: String
    let text: String
    let lang: String
}

enum OfflineWiki {
    static let changed = Notification.Name("samut-offline-packs")
    /// (tests put theirs elsewhere)
    static var dir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("SamutWiki", isDirectory: true)
    }()
    static let usual = dir
    static func file(_ id: String) -> URL {
        if dir == usual, WikiPack.all.contains(where: { $0.id == id && $0.inside }), let base = Bundle.module.resourceURL {
            return base.appendingPathComponent("Wiki", isDirectory: true).appendingPathComponent(id + ".samutpack")
        }
        return dir.appendingPathComponent(id + ".samutpack")
    }
    /// which packs can be downloaded now, and how big they are (MB); asked for once
    private(set) static var there: [String: Int] = [:]
    private static var asked = false
    static func ask() {
        guard !asked, OrbitNet.isOnline else { return }
        asked = true
        for p in WikiPack.all where !p.inside {
            var r = URLRequest(url: p.url, timeoutInterval: 15)
            r.httpMethod = "HEAD"
            URLSession.shared.dataTask(with: r) { _, resp, _ in
                guard let h = resp as? HTTPURLResponse, h.statusCode == 200, h.expectedContentLength > 0 else { return }
                let mb = Int((Double(h.expectedContentLength) / 1_000_000).rounded())
                DispatchQueue.main.async {
                    there[p.id] = mb
                    NotificationCenter.default.post(name: changed, object: nil)
                }
            }.resume()
        }
    }
    static func mb(_ p: WikiPack) -> Int { there[p.id] ?? p.mb }
    static func has(_ id: String) -> Bool { FileManager.default.fileExists(atPath: file(id).path) }
    static var any: Bool { WikiPack.all.contains { has($0.id) } }

    static func remove(_ id: String) {
        try? FileManager.default.removeItem(at: file(id))
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// a title or word as the pack keeps it (the same as key() in build.py)
    static func key(_ s: String) -> String {
        let thai = s.unicodeScalars.contains { (0x0E00...0x0E7F).contains(Int($0.value)) }
        let flat: String = thai ? s.precomposedStringWithCanonicalMapping : s.decomposedStringWithCompatibilityMapping
        var u = String.UnicodeScalarView()
        for c in flat.unicodeScalars where !(0x300...0x36F).contains(Int(c.value)) { u.append(c) }
        let low = String(u).lowercased()
        var out = ""
        for c in low.unicodeScalars {
            let v = Int(c.value)
            if c == "-" || c == "_" || c == "'" || c == "\"" || v == 0x2019 || v == 0x201C || v == 0x201D || (0x2010...0x2015).contains(v) { out.append(" ") } else { out.unicodeScalars.append(c) }
        }
        return out.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// what to try for a word that was selected: as it is, without what's around it, and the singular
    static func tries(_ term: String) -> [String] {
        let trimmed = term.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,;:!?()[]{}“”\"'…")))
        let k = key(trimmed)
        guard !k.isEmpty, k.count <= 120 else { return [] }
        var out = [k]
        if k.hasSuffix("ies"), k.count > 5 { out.append(String(k.dropLast(3)) + "y") }
        if k.hasSuffix("es"), k.count > 4 { out.append(String(k.dropLast(2))) }
        if k.hasSuffix("s"), k.count > 3 { out.append(String(k.dropLast(1))) }
        return out
    }

    /// (off the main thread) the article for a word, from the packs in its language; and titles that begin with it
    static func find(_ term: String, packs ids: [String]? = nil) -> (found: WikiFound?, near: [String]) {
        let lang = LookUpController.isThai(term) ? "th" : "en"
        let words = tries(term)
        var near: [String] = []
        for p in ids ?? WikiPack.all.filter({ $0.lang == lang }).map({ $0.id }) where has(p) {
            var db: OpaquePointer?
            guard sqlite3_open_v2(file(p).path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); continue }
            defer { sqlite3_close(db) }
            for w in words {
                if let f = article(db, w, lang) { return (f, []) }
            }
            if let w = words.first, w.count >= 3 {
                for t in beginning(db, w) where !near.contains(t) { near.append(t) }
            }
        }
        return (nil, Array(near.prefix(6)))
    }

    private static let copied = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private static func article(_ db: OpaquePointer?, _ k: String, _ lang: String) -> WikiFound? {
        var st: OpaquePointer?
        let sql = "select a.title, a.at, a.len, b.data from titles t join articles a on a.id = t.id join blocks b on b.id = a.block where t.key = ?"
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(st) }
        sqlite3_bind_text(st, 1, k, -1, copied)
        guard sqlite3_step(st) == SQLITE_ROW, let t = sqlite3_column_text(st, 0), let raw = sqlite3_column_blob(st, 3) else { return nil }
        let title = String(cString: t)
        let at = Int(sqlite3_column_int64(st, 1)), len = Int(sqlite3_column_int64(st, 2))
        let packed = NSData(bytes: raw, length: Int(sqlite3_column_bytes(st, 3)))
        guard let block = try? packed.decompressed(using: .lzma), at >= 0, len > 0, at + len <= block.length else { return nil }
        let text = String(decoding: block.subdata(with: NSRange(location: at, length: len)), as: UTF8.self)
        return WikiFound(title: title, text: text, lang: lang)
    }

    private static func beginning(_ db: OpaquePointer?, _ k: String) -> [String] {
        var st: OpaquePointer?
        let sql = "select distinct a.title from titles t join articles a on a.id = t.id where t.key >= ? and t.key < ? limit 6"
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(st) }
        sqlite3_bind_text(st, 1, k, -1, copied)
        sqlite3_bind_text(st, 2, k + "\u{FFFF}", -1, copied)
        var out: [String] = []
        while sqlite3_step(st) == SQLITE_ROW { if let t = sqlite3_column_text(st, 0) { out.append(String(cString: t)) } }
        return out
    }

    /// (off the main thread) is it a whole pack?
    static func isPack(_ u: URL) -> Bool {
        var db: OpaquePointer?
        guard sqlite3_open_v2(u.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); return false }
        defer { sqlite3_close(db) }
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, "select (select v from meta where k = 'count') = (select count(*) from articles) and (select count(*) from blocks) > 0", -1, &st, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(st) }
        return sqlite3_step(st) == SQLITE_ROW && sqlite3_column_int(st, 0) == 1
    }
}

/// downloads packs; goes on while Samut is in the background
final class PackLoader: NSObject, URLSessionDownloadDelegate {
    static let shared = PackLoader()
    private let wantedKey = "samut-packs-loading"
    /// (main thread) id → how far, 0…1
    private(set) var going: [String: Double] = [:]
    private(set) var failed: [String: String] = [:]
    private var told = Date.distantPast
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier: "com.ponpaul.orbit.packs")
        c.isDiscretionary = false
        c.sessionSendsLaunchEvents = false
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    /// a download that was going when Samut was closed goes on
    func resume() {
        guard !(UserDefaults.standard.stringArray(forKey: wantedKey) ?? []).isEmpty else { return }
        session.getAllTasks { tasks in
            let ids: [String] = tasks.compactMap { $0.taskDescription }
            DispatchQueue.main.async {
                for i in ids where self.going[i] == nil { self.going[i] = 0 }
                UserDefaults.standard.set(ids, forKey: self.wantedKey)
                self.tell(true)
            }
        }
    }

    func start(_ p: WikiPack) {
        guard going[p.id] == nil else { return }
        failed[p.id] = nil
        let space = (try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? Int64.max
        // (twice: it is there twice for a moment)
        guard space > Int64(OfflineWiki.mb(p)) * 2_100_000 else {
            failed[p.id] = "Not enough space on this \(OrbitDevice.name)"
            tell(true)
            return
        }
        going[p.id] = 0
        let t = session.downloadTask(with: p.url)
        t.taskDescription = p.id
        t.countOfBytesClientExpectsToReceive = Int64(OfflineWiki.mb(p)) * 1_000_000
        t.resume()
        UserDefaults.standard.set(Array(going.keys), forKey: wantedKey)
        tell(true)
    }

    func cancel(_ id: String) {
        session.getAllTasks { $0.filter { $0.taskDescription == id }.forEach { $0.cancel() } }
        end(id, nil)
    }

    private func end(_ id: String, _ problem: String?) {
        going[id] = nil
        failed[id] = problem
        UserDefaults.standard.set(Array(going.keys), forKey: wantedKey)
        tell(true)
    }

    private func tell(_ now: Bool) {
        guard now || Date().timeIntervalSince(told) > 0.7 else { return }
        told = Date()
        NotificationCenter.default.post(name: OfflineWiki.changed, object: nil)
    }

    func urlSession(_ session: URLSession, downloadTask t: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten done: Int64, totalBytesExpectedToWrite total: Int64) {
        guard let id = t.taskDescription else { return }
        let part: Double = total > 0 ? Double(done) / Double(total) : 0
        DispatchQueue.main.async {
            guard self.going[id] != nil else { return }
            self.going[id] = part
            self.tell(false)
        }
    }

    func urlSession(_ session: URLSession, downloadTask t: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = t.taskDescription else { return }
        let fm = FileManager.default
        let code = (t.response as? HTTPURLResponse)?.statusCode ?? 0
        var ok = false
        if (200..<300).contains(code), OfflineWiki.isPack(location) {
            try? fm.createDirectory(at: OfflineWiki.dir, withIntermediateDirectories: true)
            var to = OfflineWiki.file(id)
            try? fm.removeItem(at: to)
            ok = (try? fm.moveItem(at: location, to: to)) != nil
            // it can be downloaded again: not in the iPad's backup
            var v = URLResourceValues()
            v.isExcludedFromBackup = true
            try? to.setResourceValues(v)
        }
        DispatchQueue.main.async { self.end(id, ok ? nil : "That didn't work. Try again") }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let e = error as NSError?, let id = task.taskDescription, e.code != NSURLErrorCancelled else { return }
        DispatchQueue.main.async { self.end(id, "The download stopped. Try again") }
    }
}

/// the iPad's own translator, Thai ↔ English
enum OfflineTranslate {
    enum State { case ready, canDownload, no }

    /// answers on the main thread, within three seconds
    static func state(_ done: @escaping (State) -> Void) {
        var said = false
        let say: (State) -> Void = { s in
            guard !said else { return }
            said = true
            done(s)
        }
        #if canImport(Translation) && !targetEnvironment(simulator)
        if #available(iOS 18.0, *) {
            Task {
                let th = Locale.Language(identifier: "th"), en = Locale.Language(identifier: "en")
                let s = await LanguageAvailability().status(from: en, to: th)
                await MainActor.run {
                    switch s {
                    case .installed: say(.ready)
                    case .supported: say(.canDownload)
                    default: say(.no)
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { say(.no) }
            return
        }
        #endif
        DispatchQueue.main.async { say(.no) }
    }

    /// iPadOS asks, and downloads the languages itself
    static func download(in host: UIViewController, done: @escaping () -> Void) {
        #if canImport(Translation) && !targetEnvironment(simulator)
        if #available(iOS 18.0, *) { AppleTranslate.prepare(in: host, done: done); return }
        #endif
        done()
    }
}

/// the rows for Settings and the menu in Look Up
enum OfflineLookUpUI {
    static func words(_ p: WikiPack) -> (sub: String, button: String, remove: Bool) {
        let l = PackLoader.shared
        let mb = OfflineWiki.mb(p)
        if let part = l.going[p.id] { return ("Downloading… \(Int((part * 100).rounded()))% of \(mb) MB", "Cancel", false) }
        if OfflineWiki.has(p.id) { return ("On this \(OrbitDevice.name) · \(mb) MB", "Remove", true) }
        if let f = l.failed[p.id] { return (f, "Download", false) }
        return ("\(p.about) · \(mb) MB", "Download", false)
    }
    /// can it be got, or is it here?
    static func shown(_ p: WikiPack) -> Bool { p.inside || OfflineWiki.has(p.id) || OfflineWiki.there[p.id] != nil || PackLoader.shared.going[p.id] != nil }
    static func tap(_ p: WikiPack) {
        let l = PackLoader.shared
        if l.going[p.id] != nil { l.cancel(p.id) } else if OfflineWiki.has(p.id) { OfflineWiki.remove(p.id) } else { l.start(p) }
    }
    /// "Download for offline" in Look Up
    static func menu() -> UIMenu {
        let rows: [UIAction] = WikiPack.all.filter(shown).map { p in
            let w = words(p)
            let there = OfflineWiki.has(p.id)
            return UIAction(title: p.name, subtitle: w.sub, image: UIImage(systemName: there ? "checkmark.circle.fill" : "arrow.down.circle"), attributes: there ? .disabled : []) { _ in tap(p) }
        }
        return UIMenu(title: "Wikipedia without internet", children: rows)
    }
}
