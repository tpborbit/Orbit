import UIKit
import Capacitor
import MachO
import Darwin

/// where a crash writes what Orbit was running (open from the start, so writing needs nothing at crash time)
private var crashFD: Int32 = -1
private let crashSignals: [Int32] = [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE]

/// a crash: its kind and the code path, straight into the crash file, then the iPad's own handling
private func onCrashSignal(_ sig: Int32) {
    if crashFD >= 0 {
        let head: StaticString = "\nCRASH signal "
        _ = write(crashFD, head.utf8Start, head.utf8CodeUnitCount)
        var digits: [UInt8] = [UInt8(48 + (sig / 10) % 10), UInt8(48 + sig % 10), 10]
        _ = write(crashFD, &digits, 3)
        var frames = [UnsafeMutableRawPointer?](repeating: nil, count: 48)
        let n = backtrace(&frames, 48)
        backtrace_symbols_fd(&frames, n, crashFD)
    }
    for s in crashSignals { signal(s, SIG_DFL) }
    raise(sig)
}

/// What Orbit was doing just before it closed by itself.
/// iPadOS closes an app that uses too much memory without leaving a crash report, so Orbit keeps a short
/// list of its recent steps (with the memory in use at each) in a small file. If Orbit was on screen when it
/// stopped, the next start offers the list ("Copy report") so the cause can be found.
enum OrbitTrail {
    private static let url: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("orbit-trail.json")
    }()
    private static let queue = DispatchQueue(label: "orbit.trail", qos: .utility)
    private static var steps: [String] = []
    private static var onScreen = false
    private static var started = false
    /// the report from the run before, if it stopped while on screen
    private(set) static var previous: String?

    /// memory Orbit uses now, in MB (what iPadOS counts against its limit)
    static func memoryMB() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return r == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
    }

    /// start of a run: read how the last one ended, then begin a fresh list
    static func start() {
        guard !started else { return }
        started = true
        // the code path written by a crash last time (if any)
        let crashURL = url.deletingLastPathComponent().appendingPathComponent("orbit-crash.txt")
        let crash = (try? String(contentsOf: crashURL, encoding: .utf8)).flatMap { $0.contains("CRASH") ? $0 : nil }
        if let d = try? Data(contentsOf: url), let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
           j["onScreen"] as? Bool == true || crash != nil, let list = j["steps"] as? [String], !list.isEmpty {
            let build = j["build"] as? String ?? "?"
            previous = "Samut \(build) stopped while open. Last steps (time, memory in MB, step):\n" + list.joined(separator: "\n")
            if let c = crash { previous! += "\n" + c }
        }
        installCrashCatcher(crashURL)
        onScreen = UIApplication.shared.applicationState == .active
        let c = NotificationCenter.default
        c.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in onScreen = true; note("on screen") }
        // in the background iPadOS may close any app at any time: that's normal, not reported
        c.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in note("in background"); onScreen = false; save() }
        c.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in onScreen = false; save() }
        c.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in note("MEMORY WARNING") }
        note("start")
        sendPending()
    }

    /// a crash (Swift, Objective-C or memory fault) writes its kind and code path into orbit-crash.txt; the file
    /// starts with where Orbit's code was loaded, so the addresses can be turned into code lines
    private static func installCrashCatcher(_ file: URL) {
        crashFD = open(file.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        guard crashFD >= 0 else { return }
        var head = "build \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?")"
        for i in 0..<_dyld_image_count() {
            guard let name = _dyld_get_image_name(i).map({ String(cString: $0) }), name.contains(".app/"), let h = _dyld_get_image_header(i) else { continue }
            head += String(format: "\nimage %@ at 0x%lx", (name as NSString).lastPathComponent, UInt(bitPattern: h))
        }
        head += "\n"
        _ = head.withCString { write(crashFD, $0, strlen($0)) }
        for s in crashSignals { signal(s, onCrashSignal) }
        NSSetUncaughtExceptionHandler { e in
            // an Objective-C exception: its name and reason say a lot; then the code path
            let text = "\nCRASH exception \(e.name.rawValue): \(e.reason ?? "")\n" + e.callStackReturnAddresses.map { String(format: "0x%lx", $0.uintValue) }.joined(separator: " ") + "\n"
            if crashFD >= 0 { _ = text.withCString { write(crashFD, $0, strlen($0)) } }
        }
    }

    /// one step (kept: the last 60)
    static func note(_ step: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        let line = "\(f.string(from: Date()))  \(memoryMB())  \(step.prefix(160))"
        queue.async {
            steps.append(line)
            if steps.count > 60 { steps.removeFirst(steps.count - 60) }
        }
        save()
    }

    private static var pending = false
    /// written at most every half second (and at once when going to the background)
    private static func save() {
        let screen = onScreen
        queue.async {
            if pending { return }
            pending = true
            queue.asyncAfter(deadline: .now() + 0.15) {
                pending = false
                let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
                let j: [String: Any] = ["build": build, "onScreen": screen, "steps": steps]
                if let d = try? JSONSerialization.data(withJSONObject: j) { try? d.write(to: url, options: .atomic) }
            }
        }
    }

    /// Settings › Data & privacy › Send crash reports automatically (off until turned on)
    static var autoSend: Bool {
        get { UserDefaults.standard.bool(forKey: "orbit-crash-auto") }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-crash-auto"); if newValue { sendPending() } }
    }
    /// the last report sent (Settings › See what was sent)
    static var lastSent: String? { UserDefaults.standard.string(forKey: "orbit-crash-last") }
    /// the last report found (Settings › Copy last report), sent or not
    static var lastReport: String? { UserDefaults.standard.string(forKey: "orbit-crash-report") }

    /// The report goes to Orbit's developer: the steps (what screen, how many pages or items, memory) and the
    /// code path. Never note text, titles or pictures. One that can't go now waits for the next start.
    static func sendPending() {
        guard autoSend, let r = UserDefaults.standard.string(forKey: "orbit-crash-pending"),
              let url = URL(string: "https://xxpwplhjtanrtpxlfsnd.supabase.co/rest/v1/crash_reports") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        let key = "sb_publishable_aoKc4C3aLhegZvJxJ4qZBA_jmZYKqzf"
        req.setValue(key, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        var sys = utsname(); uname(&sys)
        let model = withUnsafeBytes(of: &sys.machine) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
        let body: [String: Any] = ["build": Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?", "os": UIDevice.current.systemVersion, "device": model, "report": String(r.prefix(60_000))]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req) { _, resp, _ in
            guard let h = resp as? HTTPURLResponse, (200..<300).contains(h.statusCode) else { return }
            UserDefaults.standard.set(r, forKey: "orbit-crash-last")
            UserDefaults.standard.removeObject(forKey: "orbit-crash-pending")
        }.resume()
    }

    /// next start after a stop while open: sent automatically (if on), and a toast with "Copy report"
    static func offerReport(in v: UIView) {
        guard let r = previous else { return }
        previous = nil
        UserDefaults.standard.set(r, forKey: "orbit-crash-report")
        UserDefaults.standard.set(r, forKey: "orbit-crash-pending")
        sendPending()
        if autoSend {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak v] in
                guard let v = v else { return }
                ShellToast.show(in: v, "Samut closed unexpectedly last time. A report was sent.", error: false, action: "Copy report") {
                    UIPasteboard.general.string = r
                }
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak v] in
            guard let v = v else { return }
            ShellToast.show(in: v, "Samut closed unexpectedly last time.", error: true, action: "Copy report") {
                UIPasteboard.general.string = r
                ShellToast.show(in: v, "Report copied. Paste it in an email to samutnotesipad@gmail.com")
            }
        }
    }
}

extension OrbitNativePlugin {
    /// { step } — a step from the web app for the report (opening, drawing items, sync…)
    @objc func trail(_ call: CAPPluginCall) {
        OrbitTrail.note("web: " + (call.getString("step") ?? ""))
        call.resolve()
    }
}
