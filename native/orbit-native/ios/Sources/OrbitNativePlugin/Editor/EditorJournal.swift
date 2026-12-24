import Foundation
import Capacitor

/// The native editor's saves, kept on disk until the web app says it stored them.
///
/// The editor hands each batch of writing to the web app ("editorSave"), which stores it in its database. If
/// iPadOS ends the web app's process in between (memory pressure while a big PDF is open, Orbit closed in the
/// background), that batch would be gone. So each batch is written here first, as a small file; the web app
/// confirms it ("editorJournalAck") once stored, and at its next start takes any it never confirmed
/// ("editorJournal") and stores them then.
enum OrbitSaveJournal {
    private static let q = DispatchQueue(label: "orbit.journal")
    private static var dir: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OrbitJournal", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private static var next: Int = {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        let top = names.compactMap { Int($0.split(separator: ".").first ?? "") }.max() ?? 0
        return max(top, UserDefaults.standard.integer(forKey: "orbit-journal-seq")) + 1
    }()

    /// keep a batch (synchronously: it's small) → its number
    static func record(_ json: String) -> Int {
        q.sync {
            let n = next
            next += 1
            UserDefaults.standard.set(n, forKey: "orbit-journal-seq")
            let at = Int(Date().timeIntervalSince1970 * 1000)
            let body = "{\"seq\":\(n),\"at\":\(at),\"save\":\(json)}"
            try? body.data(using: .utf8)?.write(to: dir.appendingPathComponent("\(n).json"), options: .atomic)
            return n
        }
    }

    /// stored by the web app: forgotten here
    static func ack(_ n: Int) {
        q.async { try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(n).json")) }
    }

    /// every batch not yet confirmed, oldest first (as one JSON array)
    static func pending() -> String {
        q.sync {
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
                .compactMap { n -> (Int, String)? in Int(n.split(separator: ".").first ?? "").map { ($0, n) } }
                .sorted { $0.0 < $1.0 }
            // (one that doesn't read whole is left out: it used to make the whole list unreadable, so none came back)
            let bodies = names.compactMap { (n: (Int, String)) -> String? in
                guard let d = try? Data(contentsOf: dir.appendingPathComponent(n.1)),
                      (try? JSONSerialization.jsonObject(with: d)) != nil else { return nil }
                return String(data: d, encoding: .utf8)
            }
            return "[" + bodies.joined(separator: ",") + "]"
        }
    }
}

extension OrbitNativePlugin {
    /// { json: "[{seq, at, save}]" }: the editor's saves the web app never confirmed
    @objc func editorJournal(_ call: CAPPluginCall) {
        call.resolve(["json": OrbitSaveJournal.pending()])
    }

    /// { seq }: this save is stored
    @objc func editorJournalAck(_ call: CAPPluginCall) {
        if let n = call.getInt("seq") { OrbitSaveJournal.ack(n) }
        call.resolve()
    }
}
