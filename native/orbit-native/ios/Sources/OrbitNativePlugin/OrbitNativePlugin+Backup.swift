import Foundation
import UIKit
import Capacitor
import UniformTypeIdentifiers

/// Automatic backups into folders you choose in the Files app: iCloud Drive, Google Drive, OneDrive (their apps
/// show up in Files), or any other place. Each notebook is saved as its Orbit file (a PDF every app opens, with
/// Orbit's editable data inside); older copies go into Versions/<notebook>/ (the last 10 are kept).
enum OrbitBackup {
    struct Slot { let id: String; let name: String; let symbol: String }
    static let slots: [Slot] = [Slot(id: "local", name: "On this \(OrbitDevice.name)", symbol: "ipad"), Slot(id: "icloud", name: "iCloud Drive", symbol: "icloud"), Slot(id: "gdrive", name: "Google Drive", symbol: "externaldrive.connected.to.line.below"), Slot(id: "onedrive", name: "OneDrive", symbol: "cloud"), Slot(id: "dropbox", name: "Dropbox", symbol: "shippingbox"), Slot(id: "other", name: "Another folder", symbol: "folder")]
    /// what can be chosen. Google Drive, OneDrive and Dropbox aren't: their apps don't let another app keep a folder of
    /// theirs (they are grey in Apple's picker). One picked long ago shows only while it is on and its folder still opens
    static var offered: [Slot] { slots.filter { !cloudApps.contains($0.id) || (isOn($0.id) && opens($0.id)) } }
    static let cloudApps: Set<String> = ["gdrive", "onedrive", "dropbox"]
    private static func opens(_ id: String) -> Bool {
        guard let u = folder(id) else { return false }
        let held = u.startAccessingSecurityScopedResource()
        defer { if held { u.stopAccessingSecurityScopedResource() } }
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: u.path, isDirectory: &dir) && dir.boolValue
    }
    /// how many older copies of each notebook stay in Versions/ (Settings › Storage)
    static var keep: Int {
        get { max(1, UserDefaults.standard.object(forKey: "orbit-backup-keep") as? Int ?? 10) }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-backup-keep") }
    }

    static func bookmarkKey(_ id: String) -> String { "orbit-backup-\(id)" }
    static func isOn(_ id: String) -> Bool {
        // on this iPad: on unless turned off (Files → On My iPad → Orbit → Orbit Backups)
        if id == "local" { return UserDefaults.standard.object(forKey: "orbit-backup-local-on") as? Bool ?? true }
        return UserDefaults.standard.bool(forKey: "orbit-backup-\(id)-on") && (UserDefaults.standard.data(forKey: bookmarkKey(id)) != nil || (id == "icloud" && OrbitSyncFolder.home != nil))
    }
    /// where a slot's copies go: the folder picked for it, or for iCloud "Backups" in Samut's own place there
    static func place(_ id: String) -> URL? {
        if let u = folder(id) { return u }
        guard id == "icloud", let h = OrbitSyncFolder.home else { return nil }
        let u = h.appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    /// the local copies: the app's own Documents folder, which the Files app shows under On My iPad → Orbit
    static var localFolder: URL {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Orbit Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static func setOn(_ id: String, _ on: Bool) { UserDefaults.standard.set(on, forKey: "orbit-backup-\(id)-on") }
    static var anyOn: Bool { slots.contains { isOn($0.id) } }
    static var last: Date? {
        get { UserDefaults.standard.object(forKey: "orbit-backup-last") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-backup-last") }
    }

    /// the folder a slot points to (and its name), from its saved bookmark
    static func folder(_ id: String) -> URL? {
        if id == "local" { return localFolder }
        guard let d = UserDefaults.standard.data(forKey: bookmarkKey(id)) else { return nil }
        var stale = false
        guard let u = try? URL(resolvingBookmarkData: d, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if stale, u.startAccessingSecurityScopedResource() {
            if let nd = try? u.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) { UserDefaults.standard.set(nd, forKey: bookmarkKey(id)) }
            u.stopAccessingSecurityScopedResource()
        }
        return u
    }

    /// (`backup`: copies go there too. A folder picked to sync with isn't switched on for backups by itself)
    static func remember(_ id: String, _ url: URL, backup: Bool = true) -> Bool {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let d = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else { return false }
        UserDefaults.standard.set(d, forKey: bookmarkKey(id))
        if backup { setOn(id, true) }
        return true
    }

    static func safe(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "[\\\\/:*?\"<>|]+", with: "-", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "Untitled" : String(t.prefix(120))
    }

    /// writes one notebook into every folder that's on (`only`: just these); how many it reached, and which it didn't
    static func write(name: String, data: Data, only: [String]? = nil) -> (reached: Int, missed: [String]) {
        var n = 0
        var missed: [String] = []
        let base = safe(name)
        let stamp: String = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HHmmss"; return f.string(from: Date()) }()
        for s in slots where isOn(s.id) {
            if let o = only, !o.contains(s.id) { continue }
            guard let root = place(s.id) else { missed.append(s.id); continue }
            var wrote = false
            let ok = root.startAccessingSecurityScopedResource()
            defer { if ok { root.stopAccessingSecurityScopedResource() } }
            var err: NSError?
            NSFileCoordinator().coordinate(writingItemAt: root, options: [], error: &err) { dir in
                let fm = FileManager.default
                let file = dir.appendingPathComponent(base + ".pdf")
                // the copy that was there goes into Versions (the last 10 kept)
                var aside: URL?
                if fm.fileExists(atPath: file.path) {
                    let vdir = dir.appendingPathComponent("Versions", isDirectory: true).appendingPathComponent(base, isDirectory: true)
                    try? fm.createDirectory(at: vdir, withIntermediateDirectories: true)
                    let kept = vdir.appendingPathComponent("\(base) \(stamp).pdf")
                    if (try? fm.moveItem(at: file, to: kept)) != nil { aside = kept }
                    let old = ((try? fm.contentsOfDirectory(at: vdir, includingPropertiesForKeys: [.creationDateKey])) ?? []).sorted { $0.lastPathComponent > $1.lastPathComponent }
                    for u in old.dropFirst(keep) { try? fm.removeItem(at: u) }
                }
                if (try? data.write(to: file, options: .atomic)) != nil {
                    wrote = true
                } else if let a = aside {
                    // no room: the copy that was there goes back to its place
                    try? fm.moveItem(at: a, to: file)
                }
            }
            if wrote { n += 1 } else { missed.append(s.id) }
        }
        if n > 0 { last = Date() }
        return (n, missed)
    }

    /// Settings → Storage: pick the folder for a slot (the Files picker opens there if it can)
    static func pickFolder(_ id: String, backup: Bool = true, from host: UIViewController, done: @escaping (Bool) -> Void) {
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        p.allowsMultipleSelection = false
        if id == "icloud", let ub = FileManager.default.url(forUbiquityContainerIdentifier: nil) { p.directoryURL = ub }
        let d = FolderPickDelegate { url in done(url.map { remember(id, $0, backup: backup) } ?? false) }
        p.delegate = d
        objc_setAssociatedObject(p, &FolderPickDelegate.key, d, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        host.present(p, animated: true)
    }

    static func folderName(_ id: String) -> String? {
        if id == "local" { return "Files → On My \(OrbitDevice.name) → Samut → Orbit Backups" }
        guard let u = folder(id) else { return id == "icloud" && OrbitSyncFolder.home != nil ? "iCloud Drive / Samut / Backups" : nil }
        // "iCloud Drive / Orbit Backups": the last two parts of the path
        let parts = u.pathComponents.filter { !$0.hasPrefix("com~") && $0 != "/" && $0 != "Mobile Documents" }
        return parts.suffix(2).joined(separator: " / ")
    }
}

final class FolderPickDelegate: NSObject, UIDocumentPickerDelegate {
    static var key = 0
    let done: (URL?) -> Void
    init(_ done: @escaping (URL?) -> Void) { self.done = done }
    func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(urls.first) }
    func documentPickerWasCancelled(_ c: UIDocumentPickerViewController) { done(nil) }
}

extension OrbitNativePlugin {
    /// which backup folders are on (the web app backs up only when one is)
    @objc func backupTargets(_ call: CAPPluginCall) {
        call.resolve(["on": OrbitBackup.anyOn, "targets": OrbitBackup.slots.filter { OrbitBackup.isOn($0.id) }.map { $0.name }, "last": (OrbitBackup.last?.timeIntervalSince1970 ?? 0) * 1000])
    }

    /// one notebook's Orbit file into every backup folder that's on
    @objc func backupWrite(_ call: CAPPluginCall) {
        guard let b64 = call.getString("data"), let data = Data(base64Encoded: b64) else { return call.reject("No data") }
        let name = call.getString("name") ?? "Notebook"
        let only = call.getArray("only", String.self)
        DispatchQueue.global(qos: .utility).async {
            let r = OrbitBackup.write(name: name, data: data, only: only)
            call.resolve(["written": r.reached, "missed": r.missed])
        }
    }
}

/// Sync folders (Settings → Storage → Sync): Orbit's library kept in a folder you pick in iCloud Drive, Google Drive,
/// OneDrive or anywhere in Files, read when Orbit or a notebook opens and written when a notebook closes. The web
/// app does the merging (features/sync/folderSync.ts); this reads and writes the files in "Orbit Sync" there.
enum OrbitSyncFolder {
    /// iCloud's other versions of a file, by the read that handed them to the web app
    private static let versionLock = NSLock()
    private static var versionReads: [Int: [NSObject]] = [:]
    private static var versionCount = 0
    static func remember(_ versions: [NSFileVersion]) -> Int {
        versionLock.lock()
        defer { versionLock.unlock() }
        versionCount += 1
        if versionReads.count > 200 { versionReads.removeAll() }
        versionReads[versionCount] = versions.compactMap { $0.persistentIdentifier as? NSObject }
        return versionCount
    }
    static func remembered(_ read: Double) -> [NSObject] {
        versionLock.lock()
        defer { versionLock.unlock() }
        return versionReads.removeValue(forKey: Int(read)) ?? []
    }

    /// Samut's own place in iCloud Drive (iCloud Drive › Samut), when this iPad is signed in to iCloud: nothing to pick,
    /// and the same one on every iPad. Asked for once, off the main thread (the first time can take a moment)
    private static let homeLock = NSLock()
    private static var homeURL: URL?
    static var home: URL? {
        homeLock.lock()
        defer { homeLock.unlock() }
        return homeURL
    }
    static func findHome() {
        let u = FileManager.default.url(forUbiquityContainerIdentifier: "iCloud.com.ponpaul.orbit")?.appendingPathComponent("Documents", isDirectory: true)
        if let u = u { try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true) }
        homeLock.lock()
        homeURL = u
        homeLock.unlock()
    }
    /// the folder a slot syncs in: the one picked for it, or for iCloud Samut's own place
    static func root(_ slot: String) -> URL? {
        if slot == "icloud", useHome, let h = home { return h }
        return OrbitBackup.folder(slot) ?? (slot == "icloud" ? home : nil)
    }
    /// a folder was picked in iCloud Drive before Samut had its own place there: it stays in use until it's moved
    static var useHome: Bool {
        get { UserDefaults.standard.bool(forKey: "orbit-sync-icloud-home") }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-sync-icloud-home") }
    }
    static var inHome: Bool { home != nil && (useHome || OrbitBackup.folder("icloud") == nil) }
    static func folderName(_ slot: String) -> String? {
        if slot == "icloud", inHome { return "iCloud Drive / Samut" }
        return OrbitBackup.folderName(slot)
    }
    /// "Orbit Sync" in it. Picked itself on the second iPad ("choose the same folder"), it is the one: another "Orbit Sync"
    /// was made inside it, and the two iPads shared nothing. (One made inside it before, with notes in it, goes on being used)
    static func inside(_ root: URL) -> URL {
        let nested = root.appendingPathComponent("Orbit Sync", isDirectory: true)
        guard root.lastPathComponent == "Orbit Sync" else { return nested }
        let fm = FileManager.default
        let used = fm.fileExists(atPath: nested.appendingPathComponent("library.json").path) || fm.fileExists(atPath: nested.appendingPathComponent(".library.json.icloud").path)
        let here = fm.fileExists(atPath: root.appendingPathComponent("library.json").path) || fm.fileExists(atPath: root.appendingPathComponent(".library.json.icloud").path)
        return used && !here ? nested : root
    }

    static func isOn(_ id: String) -> Bool { _ = offOnce; return UserDefaults.standard.bool(forKey: "orbit-sync-\(id)-on") }
    /// sync folders start off: once, every folder that was switched on before is switched off (the owner's choice)
    private static let offOnce: Void = {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "orbit-sync-default-off-1") else { return }
        for s in OrbitBackup.slots { d.set(false, forKey: "orbit-sync-\(s.id)-on") }
        d.set(true, forKey: "orbit-sync-default-off-1")
    }()

    /// A file in the folder, before it's read: iCloud's copy here can be missing or not up to date yet. Starts the
    /// download and waits (outside any file coordination, so iCloud can write it) up to `wait` seconds.
    /// true: here and current · false: not in the folder · nil: not ready (read again later, and never write over it)
    static func ready(_ slot: String, _ path: String, wait: TimeInterval = 8) -> Bool? {
        guard let root = OrbitSyncFolder.root(slot) else { return nil }
        let ok = root.startAccessingSecurityScopedResource()
        defer { if ok { root.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let u = inside(root).appendingPathComponent(path)
        let placeholder = u.deletingLastPathComponent().appendingPathComponent("." + u.lastPathComponent + ".icloud")
        let cloud = fm.isUbiquitousItem(at: u) || fm.fileExists(atPath: placeholder.path)
        if !cloud {
            if fm.fileExists(atPath: u.path) { return true }
            // Google Drive, OneDrive…: a file their app hasn't brought here yet isn't seen until it's asked for by name
            // (taken as "not in the folder", this iPad's library was written over it)
            var found = false
            var err: NSError?
            NSFileCoordinator().coordinate(readingItemAt: u, options: [.withoutChanges], error: &err) { r in found = fm.fileExists(atPath: r.path) }
            return found
        }
        try? fm.startDownloadingUbiquitousItem(at: u)
        let end = Date().addingTimeInterval(wait)
        repeat {
            var v = u
            v.removeAllCachedResourceValues()
            if let st = try? v.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus, st == .current,
               fm.fileExists(atPath: u.path) { return true }
            Thread.sleep(forTimeInterval: 0.3)
        } while Date() < end
        OrbitTrail.note("sync folder: \(path) not downloaded yet")
        return nil
    }
    static func setOn(_ id: String, _ on: Bool) { UserDefaults.standard.set(on, forKey: "orbit-sync-\(id)-on") }
    /// the slots that sync (a folder picked for it, sync switched on); "local" never syncs (it's this iPad)
    static var on: [String] { OrbitBackup.slots.map { $0.id }.filter { $0 != "local" && isOn($0) && root($0) != nil } }

    /// run with the slot's "Orbit Sync" folder open (security scope + file coordination)
    static func with<T>(_ slot: String, writing: Bool, _ body: (URL) -> T?) -> T? {
        guard let root = OrbitSyncFolder.root(slot) else { return nil }
        let ok = root.startAccessingSecurityScopedResource()
        defer { if ok { root.stopAccessingSecurityScopedResource() } }
        let dir = inside(root)
        if writing { try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        var out: T?
        var err: NSError?
        let c = NSFileCoordinator()
        if writing { c.coordinate(writingItemAt: dir, options: [], error: &err) { out = body($0) } }
        else { c.coordinate(readingItemAt: dir, options: [], error: &err) { out = body($0) } }
        return out
    }

    static func safePath(_ p: String) -> String? {
        let parts = p.split(separator: "/").map(String.init)
        guard !parts.isEmpty, !parts.contains(where: { $0 == ".." || $0.isEmpty }) else { return nil }
        return parts.joined(separator: "/")
    }
}

extension OrbitNativePlugin {
    /// { slots: [{ id, name, folder, on }] } — every storage choice that has a folder
    @objc func syncSlots(_ call: CAPPluginCall) {
        DispatchQueue.global(qos: .userInitiated).async {
            if OrbitSyncFolder.home == nil { OrbitSyncFolder.findHome() }
            let list: [[String: Any]] = OrbitBackup.slots.filter { $0.id != "local" }.map { s in
                ["id": s.id, "name": s.name, "folder": OrbitSyncFolder.folderName(s.id) ?? "", "on": OrbitSyncFolder.isOn(s.id) && OrbitSyncFolder.root(s.id) != nil]
            }
            let wanted: [String] = OrbitBackup.slots.map { $0.id }.filter { $0 != "local" && OrbitSyncFolder.isOn($0) }
            call.resolve(["slots": list, "on": OrbitSyncFolder.on, "wanted": wanted])
        }
    }

    /// { slot, path } → { exists, text? | b64?, modified }
    @objc func syncRead(_ call: CAPPluginCall) {
        guard let slot = call.getString("slot"), let path = call.getString("path").flatMap(OrbitSyncFolder.safePath) else { return call.reject("Bad path") }
        let binary = call.getBool("binary") ?? false
        DispatchQueue.global(qos: .utility).async {
            guard OrbitSyncFolder.root(slot) != nil else { return call.resolve(["exists": false, "error": "The folder can't be reached"]) }
            // iCloud: not downloaded (or not current) yet → "pending": the web app skips this folder for now
            switch OrbitSyncFolder.ready(slot, path) {
            case .none: return call.resolve(["exists": true, "pending": true])
            case .some(false): return call.resolve(["exists": false])
            default: break
            }
            let r: [String: Any] = OrbitSyncFolder.with(slot, writing: false) { dir in
                let u = dir.appendingPathComponent(path)
                // it's there but can't be read right now: "pending", never "not there" (that let it be written over)
                guard let d = try? Data(contentsOf: u) else { return ["exists": true, "pending": true] }
                let m = ((try? FileManager.default.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
                if binary { return ["exists": true, "b64": d.base64EncodedString(), "modified": m * 1000] }
                var out: [String: Any] = ["exists": true, "text": String(data: d, encoding: .utf8) ?? "", "modified": m * 1000]
                // two iPads wrote it while offline: iCloud shows one and keeps the other. The web app joins them
                let kept: [NSFileVersion] = NSFileVersion.unresolvedConflictVersionsOfItem(at: u) ?? []
                if !kept.isEmpty {
                    var others: [String] = []
                    for v in kept {
                        // (one that can't be read yet: nothing is written over it meanwhile)
                        guard let t = (try? Data(contentsOf: v.url)).flatMap({ String(data: $0, encoding: .utf8) }) else { return ["exists": true, "pending": true] }
                        others.append(t)
                    }
                    out["others"] = others
                    out["at"] = OrbitSyncFolder.remember(kept)
                }
                return out
            } ?? ["exists": false, "error": "The folder can't be reached"]
            call.resolve(r)
        }
    }

    /// a library file (PDF or picture) copied between this iPad's own copy and a sync folder, file to file —
    /// never through the web app as text (big PDFs that way ran the app out of memory).
    /// { slot, path, fileId, pdf, toFolder } → { ok, path? } (path: this iPad's copy, after reading from the folder)
    @objc func syncCopy(_ call: CAPPluginCall) {
        guard let slot = call.getString("slot"), let path = call.getString("path").flatMap(OrbitSyncFolder.safePath),
              let id = call.getString("fileId"), !id.isEmpty else { return call.reject("Bad path") }
        let local = (call.getBool("pdf") ?? false) ? OrbitPdf.pdfURL(id) : Gif.diskURL(id)
        let toFolder = call.getBool("toFolder") ?? false
        OrbitTrail.note("sync folder: file \(id.prefix(8)) \(toFolder ? "out" : "in")")
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            if !toFolder, OrbitSyncFolder.ready(slot, path, wait: 30) != true { return call.resolve(["ok": false, "pending": true]) }
            let ok: Bool = OrbitSyncFolder.with(slot, writing: toFolder) { dir in
                let u = dir.appendingPathComponent(path)
                if toFolder {
                    guard fm.fileExists(atPath: local.path) else { return false }
                    try? fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                    // copied beside it first, then put in place: a copy that stops halfway never leaves half a file there
                    let part = u.deletingLastPathComponent().appendingPathComponent("." + u.lastPathComponent + ".part")
                    try? fm.removeItem(at: part)
                    guard (try? fm.copyItem(at: local, to: part)) != nil else { try? fm.removeItem(at: part); return false }
                    try? fm.removeItem(at: u)
                    return (try? fm.moveItem(at: part, to: u)) != nil
                }
                guard fm.fileExists(atPath: u.path) else { return false }
                let part = local.appendingPathExtension("in")
                try? fm.removeItem(at: part)
                guard (try? fm.copyItem(at: u, to: part)) != nil else { return false }
                try? fm.removeItem(at: local)
                return (try? fm.moveItem(at: part, to: local)) != nil
            } ?? false
            call.resolve(ok && !toFolder ? ["ok": true, "path": local.path] : ["ok": ok])
        }
    }

    /// { slot, path, text | b64 } → { ok }
    @objc func syncWrite(_ call: CAPPluginCall) {
        guard let slot = call.getString("slot"), let path = call.getString("path").flatMap(OrbitSyncFolder.safePath) else { return call.reject("Bad path") }
        let data: Data? = call.getString("b64").flatMap { Data(base64Encoded: $0) } ?? call.getString("text")?.data(using: .utf8)
        guard let data = data else { return call.reject("No data") }
        let settled = call.getDouble("settled")
        DispatchQueue.global(qos: .utility).async {
            let ok: Bool = OrbitSyncFolder.with(slot, writing: true) { dir in
                let u = dir.appendingPathComponent(path)
                try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
                guard (try? data.write(to: u, options: .atomic)) != nil else { return false }
                // the other versions that were read are in this one now (one that came since stays for next time)
                if let at = settled {
                    let read: [NSObject] = OrbitSyncFolder.remembered(at)
                    for v in NSFileVersion.unresolvedConflictVersionsOfItem(at: u) ?? [] {
                        guard let id = v.persistentIdentifier as? NSObject, read.contains(where: { $0.isEqual(id) }) else { continue }
                        v.isResolved = true
                    }
                }
                return true
            } ?? false
            call.resolve(["ok": ok])
        }
    }

    /// { slot, dir } → { names }
    @objc func syncList(_ call: CAPPluginCall) {
        guard let slot = call.getString("slot") else { return call.reject("No slot") }
        let sub = call.getString("dir").flatMap(OrbitSyncFolder.safePath)
        DispatchQueue.global(qos: .utility).async {
            let list: [String]? = OrbitSyncFolder.with(slot, writing: false) { (dir: URL) -> [String]? in
                let d = sub.map { dir.appendingPathComponent($0, isDirectory: true) } ?? dir
                let all: [String] = (try? FileManager.default.contentsOfDirectory(atPath: d.path)) ?? []
                return all.compactMap { (n: String) -> String? in
                    // ".name.icloud": in iCloud, not downloaded here yet. It is in the folder
                    if n.hasPrefix("."), n.hasSuffix(".icloud"), n.count > 8 { return String(n.dropFirst().dropLast(7)) }
                    return n.hasPrefix(".") ? nil : n
                }
            }
            guard let names = list else { return call.reject("The folder can't be reached") }
            call.resolve(["names": names])
        }
    }

    /// { slot, paths } → { at: { path: ms } }: when each last changed (0: not in the folder, or its newest copy isn't here
    /// yet: iCloud is asked to bring it, and the next look sees it)
    @objc func syncStat(_ call: CAPPluginCall) {
        guard let slot = call.getString("slot") else { return call.reject("No slot") }
        let paths: [String] = (call.getArray("paths", String.self) ?? []).compactMap(OrbitSyncFolder.safePath)
        DispatchQueue.global(qos: .utility).async {
            guard let root = OrbitSyncFolder.root(slot) else { return call.reject("The folder can't be reached") }
            let ok = root.startAccessingSecurityScopedResource()
            defer { if ok { root.stopAccessingSecurityScopedResource() } }
            let dir = OrbitSyncFolder.inside(root)
            let fm = FileManager.default
            var out: [String: Double] = [:]
            for p in paths {
                var u = dir.appendingPathComponent(p)
                u.removeAllCachedResourceValues()
                let placeholder = u.deletingLastPathComponent().appendingPathComponent("." + u.lastPathComponent + ".icloud")
                if fm.isUbiquitousItem(at: u) || fm.fileExists(atPath: placeholder.path) {
                    let st = (try? u.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]))?.ubiquitousItemDownloadingStatus
                    if st != .current {
                        try? fm.startDownloadingUbiquitousItem(at: u)
                        out[p] = 0
                        continue
                    }
                }
                let m = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0
                // (written on two iPads at once: iCloud keeps both, and they're to be joined)
                let two = m > 0 && !(NSFileVersion.unresolvedConflictVersionsOfItem(at: u) ?? []).isEmpty
                out[p] = (m * 1000).rounded() + (two ? 1 : 0)
            }
            call.resolve(["at": out])
        }
    }

    /// { slot } → { full, uploading }: what iCloud says about the folder's files. A file is written here at once and goes
    /// up later, so a full iCloud only shows on the files themselves (other clouds don't tell)
    @objc func syncHealth(_ call: CAPPluginCall) {
        guard let slot = call.getString("slot") else { return call.reject("No slot") }
        DispatchQueue.global(qos: .utility).async {
            var full = false
            var uploading = 0
            guard let root = OrbitSyncFolder.root(slot) else { return call.reject("The folder can't be reached") }
            let ok = root.startAccessingSecurityScopedResource()
            defer { if ok { root.stopAccessingSecurityScopedResource() } }
            let dir = OrbitSyncFolder.inside(root)
            let keys: [URLResourceKey] = [.isUbiquitousItemKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemUploadingErrorKey]
            if let list = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: keys) {
                for case let u as URL in list {
                    guard let v = try? u.resourceValues(forKeys: Set(keys)), v.isUbiquitousItem == true else { continue }
                    if v.ubiquitousItemIsUploaded == false { uploading += 1 }
                    if let e = v.ubiquitousItemUploadingError, e.code == NSUbiquitousFileNotUploadedDueToQuotaError { full = true }
                }
            }
            call.resolve(["full": full, "uploading": uploading])
        }
    }

    /// { slot, on }: sync with that folder on/off (picks the folder first when there's none)
    @objc func syncSet(_ call: CAPPluginCall) {
        guard let slot = call.getString("slot") else { return call.reject("No slot") }
        let on = call.getBool("on") ?? true
        if call.getBool("home") ?? false { OrbitSyncFolder.useHome = true }
        DispatchQueue.main.async { [weak self] in
            if !on || OrbitSyncFolder.root(slot) != nil {
                // one place at a time: the notes go to the one chosen last
                if on { for s in OrbitBackup.slots where s.id != slot { OrbitSyncFolder.setOn(s.id, false) } }
                OrbitSyncFolder.setOn(slot, on)
                return call.resolve(["on": on])
            }
            guard let host = self?.bridge?.viewController else { return call.resolve(["on": false]) }
            var top: UIViewController = host
            while let p = top.presentedViewController { top = p }
            OrbitBackup.pickFolder(slot, backup: false, from: top) { ok in
                if ok { for s in OrbitBackup.slots where s.id != slot { OrbitSyncFolder.setOn(s.id, false) } }
                OrbitSyncFolder.setOn(slot, ok)
                call.resolve(["on": ok])
            }
        }
    }
}
