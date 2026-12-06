import Foundation
import UIKit
import Capacitor
import UniformTypeIdentifiers

/// Automatic backups into folders you choose in the Files app: iCloud Drive, Google Drive, OneDrive (their apps
/// show up in Files), or any other place. Each notebook is saved as its Orbit file (a PDF every app opens, with
/// Orbit's editable data inside); older copies go into Versions/<notebook>/ (the last 10 are kept).
enum OrbitBackup {
    struct Slot { let id: String; let name: String; let symbol: String }
    static let slots: [Slot] = [Slot(id: "local", name: "On this iPad", symbol: "ipad"), Slot(id: "icloud", name: "iCloud Drive", symbol: "icloud"), Slot(id: "gdrive", name: "Google Drive", symbol: "externaldrive.connected.to.line.below"), Slot(id: "onedrive", name: "OneDrive", symbol: "cloud"), Slot(id: "other", name: "Another folder", symbol: "folder")]
    static let keep = 10

    static func bookmarkKey(_ id: String) -> String { "orbit-backup-\(id)" }
    static func isOn(_ id: String) -> Bool {
        // on this iPad: on unless turned off (Files → On My iPad → Orbit → Orbit Backups)
        if id == "local" { return UserDefaults.standard.object(forKey: "orbit-backup-local-on") as? Bool ?? true }
        return UserDefaults.standard.bool(forKey: "orbit-backup-\(id)-on") && UserDefaults.standard.data(forKey: bookmarkKey(id)) != nil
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

    static func remember(_ id: String, _ url: URL) -> Bool {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let d = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else { return false }
        UserDefaults.standard.set(d, forKey: bookmarkKey(id))
        setOn(id, true)
        return true
    }

    static func safe(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "[\\\\/:*?\"<>|]+", with: "-", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "Untitled" : String(t.prefix(120))
    }

    /// writes one notebook into every folder that's on; returns how many folders it reached
    @discardableResult
    static func write(name: String, data: Data) -> Int {
        var n = 0
        let base = safe(name)
        let stamp: String = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HHmm"; return f.string(from: Date()) }()
        for s in slots where isOn(s.id) {
            guard let root = folder(s.id) else { continue }
            let ok = root.startAccessingSecurityScopedResource()
            defer { if ok { root.stopAccessingSecurityScopedResource() } }
            var err: NSError?
            NSFileCoordinator().coordinate(writingItemAt: root, options: [], error: &err) { dir in
                let fm = FileManager.default
                let file = dir.appendingPathComponent(base + ".pdf")
                // the copy that was there goes into Versions (the last 10 kept)
                if fm.fileExists(atPath: file.path) {
                    let vdir = dir.appendingPathComponent("Versions", isDirectory: true).appendingPathComponent(base, isDirectory: true)
                    try? fm.createDirectory(at: vdir, withIntermediateDirectories: true)
                    try? fm.moveItem(at: file, to: vdir.appendingPathComponent("\(base) \(stamp).pdf"))
                    let old = ((try? fm.contentsOfDirectory(at: vdir, includingPropertiesForKeys: [.creationDateKey])) ?? []).sorted { $0.lastPathComponent > $1.lastPathComponent }
                    for u in old.dropFirst(keep) { try? fm.removeItem(at: u) }
                }
                if (try? data.write(to: file, options: .atomic)) != nil { n += 1 }
            }
        }
        if n > 0 { last = Date() }
        return n
    }

    /// Settings → Storage: pick the folder for a slot (the Files picker opens there if it can)
    static func pickFolder(_ id: String, from host: UIViewController, done: @escaping (Bool) -> Void) {
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        p.allowsMultipleSelection = false
        if id == "icloud", let ub = FileManager.default.url(forUbiquityContainerIdentifier: nil) { p.directoryURL = ub }
        let d = FolderPickDelegate { url in done(url.map { remember(id, $0) } ?? false) }
        p.delegate = d
        objc_setAssociatedObject(p, &FolderPickDelegate.key, d, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        host.present(p, animated: true)
    }

    static func folderName(_ id: String) -> String? {
        if id == "local" { return "Files → On My iPad → Orbit → Orbit Backups" }
        guard let u = folder(id) else { return nil }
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
        DispatchQueue.global(qos: .utility).async {
            let n = OrbitBackup.write(name: name, data: data)
            call.resolve(["written": n])
        }
    }
}
