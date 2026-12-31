import Foundation
import UIKit
import Photos
import EventKit
import Capacitor

/// Orbit's own iPad features.
///  - Apple Pencil double-tap → "pencilDoubleTap" event (with the user's system setting)
///  - recentPhotos / photo → the Goodnotes-style photo strip in the image tool
@objc(OrbitNativePlugin)
public class OrbitNativePlugin: CAPPlugin, CAPBridgedPlugin, UIPencilInteractionDelegate {
    public let identifier = "OrbitNativePlugin"
    public let jsName = "OrbitNative"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "photoAccess", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "recentPhotos", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "photo", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pencilAction", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "beginBackground", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "stageOpened", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "endBackground", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "calendarAccess", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "calendars", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "calendarEvents", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "saveCalendarEvent", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "backupTargets", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "notebookUnlock", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "transcribe", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "backupWrite", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "deleteCalendarEvent", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pdfStatus", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pdfWrite", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "syncCopy", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "trail", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "pdfRender", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openEditor", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "editorSnapshots", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "editorJournal", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "editorJournalAck", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "editorWarm", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "editorPrewarm", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "editorResume", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "petsSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "petsCheer", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "selfTest", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "studySet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "officeToPdf", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "unlockPdf", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "unlockPdfAsk", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openWindow", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "openWebImport", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "setDragTargets", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "windowStart", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "shellStart", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "gate", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "signInWays", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "appleSignIn", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "webSignIn", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "windowsBroadcast", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "syncSlots", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "syncRead", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "syncWrite", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "syncList", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "syncStat", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "syncSet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "syncHealth", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "shellState", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "shellReply", returnType: CAPPluginReturnPromise)
    ]

    var docDrag: DocDragHelper?
    private var pencil: UIPencilInteraction?

    override public func load() {
        // a tapped task reminder opens Tasks
        bridge?.notificationRouter.localNotificationHandler = ShellNotificationTap.shared
        // the steps list for "Orbit closed unexpectedly" reports
        OrbitTrail.start()
        // this window joins the others (they tell each other what changed)
        joinWindows()
        // the web part may be ended by iPadOS before its first page came
        watchStart()
        // build 1058's extra notebook copies (no longer used; the notebooks themselves are in the app's database)
        DispatchQueue.global(qos: .background).async {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            try? FileManager.default.removeItem(at: base.appendingPathComponent("Orbit Notebooks", isDirectory: true))
        }
        DispatchQueue.main.async { [weak self] in
            OrbitPdf.screenScale = UIScreen.main.scale
            // Orbit's own start screen from the first moment (no white page while the web engine starts)
            if let host = self?.bridge?.viewController { ShellGate.show(in: host) }
            guard let self = self, let view = self.bridge?.viewController?.view else { return }
            OrbitTrail.offerReport(in: view)
            OrbitTour.showIfNew(in: view)
            let p = UIPencilInteraction()
            p.delegate = self
            view.addInteraction(p)
            self.pencil = p
            // notebooks in the library can be dragged out to either side of the screen (a new window there)
            self.installDocDrag()
            // the app-wide Study With Me player's buttons go to the web app
            OrbitStudy.send = { [weak self] action, extra in
                var d = extra
                d["action"] = action
                let json = (try? JSONSerialization.data(withJSONObject: d)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                self?.notifyListeners("studyCommand", data: ["json": json])
            }
        }
    }

    // MARK: Apple Pencil double-tap

    private static func actionName() -> String {
        switch UIPencilInteraction.preferredTapAction {
        case .ignore: return "ignore"
        case .switchEraser: return "switchEraser"
        case .switchPrevious: return "switchPrevious"
        case .showColorPalette: return "showColorPalette"
        default: return "other"
        }
    }

    public func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        notifyListeners("pencilDoubleTap", data: ["action": OrbitNativePlugin.actionName()])
    }

    @objc func pencilAction(_ call: CAPPluginCall) {
        call.resolve(["action": OrbitNativePlugin.actionName()])
    }

    // MARK: Photos

    private static func statusName(_ s: PHAuthorizationStatus) -> String {
        switch s {
        case .authorized: return "granted"
        case .limited: return "limited"
        case .denied, .restricted: return "denied"
        default: return "prompt"
        }
    }

    /// current permission; with { ask: true } shows the system prompt the first time
    @objc func photoAccess(_ call: CAPPluginCall) {
        let now = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if now == .notDetermined && call.getBool("ask", false) {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { s in
                call.resolve(["status": OrbitNativePlugin.statusName(s)])
            }
            return
        }
        call.resolve(["status": OrbitNativePlugin.statusName(now)])
    }

    /// newest photos first: [{ id, thumb (data: URL), width, height }]
    @objc func recentPhotos(_ call: CAPPluginCall) {
        let limit = max(1, min(call.getInt("limit", 60), 300))
        let side = CGFloat(max(60, min(call.getInt("size", 200), 600)))
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else {
            call.resolve(["status": OrbitNativePlugin.statusName(status), "photos": []])
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let opts = PHFetchOptions()
            opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            opts.fetchLimit = limit
            let assets = PHAsset.fetchAssets(with: .image, options: opts)
            let req = PHImageRequestOptions()
            req.isSynchronous = true
            req.deliveryMode = .opportunistic
            req.resizeMode = .fast
            req.isNetworkAccessAllowed = false
            var out: [[String: Any]] = []
            assets.enumerateObjects { asset, _, _ in
                var thumb = ""
                PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill, options: req) { img, _ in
                    if let data = img?.jpegData(compressionQuality: 0.7) {
                        thumb = "data:image/jpeg;base64," + data.base64EncodedString()
                    }
                }
                out.append(["id": asset.localIdentifier, "thumb": thumb, "width": asset.pixelWidth, "height": asset.pixelHeight])
            }
            call.resolve(["status": OrbitNativePlugin.statusName(status), "photos": out])
        }
    }

    /// one photo at full quality (max side `maxSize`, default 2400 px), saved as a temp JPEG: { path, name }
    @objc func photo(_ call: CAPPluginCall) {
        guard let id = call.getString("id"),
              let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            call.reject("Photo not found")
            return
        }
        let maxSide = CGFloat(call.getInt("maxSize", 2400))
        let req = PHImageRequestOptions()
        req.isSynchronous = false
        req.deliveryMode = .highQualityFormat
        req.resizeMode = .exact
        req.isNetworkAccessAllowed = true // iCloud photos download on demand
        let w = CGFloat(asset.pixelWidth), h = CGFloat(asset.pixelHeight)
        let k = min(1, maxSide / max(w, h, 1))
        let target = CGSize(width: (w * k).rounded(), height: (h * k).rounded())
        PHImageManager.default().requestImage(for: asset, targetSize: target, contentMode: .aspectFit, options: req) { [weak self] img, info in
            if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
            guard let img = img, let data = img.jpegData(compressionQuality: 0.9) else {
                call.reject("Couldn’t load the photo")
                return
            }
            let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("orbit-photo-\(UUID().uuidString).jpg")
            do {
                try data.write(to: url)
            } catch {
                call.reject("Couldn’t save the photo")
                return
            }
            let path = self?.bridge?.portablePath(fromLocalURL: url)?.absoluteString ?? url.absoluteString
            call.resolve(["path": path, "name": "Photo.jpg"])
        }
    }

    // MARK: Finish syncing after leaving the app
    // iPadOS gives an app ~30 s after it leaves the screen when it asks for it; Orbit uses that to
    // upload the last changes. The JS side ends the task as soon as the upload is done.

    // MARK: A file another app handed to Orbit (share sheet, Open in, Files)
    // iPadOS 27 can hand over a file that isn't fully there yet (iCloud / Drive still downloading, or an
    // original opened in place): reading it straight away failed some of the time. Orbit now takes its own copy
    // first — a coordinated read, off the main thread, so the provider finishes downloading — and tries once
    // more after a moment if that copy came out empty. A failure says why, on top of everything.

    @objc func stageOpened(_ call: CAPPluginCall) {
        guard let raw = call.getString("url"), let url = URL(string: raw) ?? URL(string: raw.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? raw) else {
            call.reject("No file")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            var r = ShellImportPicker.stage([url])
            if r.staged.isEmpty && r.skipped.isEmpty {
                Thread.sleep(forTimeInterval: 1.5)
                r = ShellImportPicker.stage([url])
            }
            DispatchQueue.main.async {
                if let f = r.staged.first {
                    call.resolve(["path": f.absoluteString, "name": f.lastPathComponent])
                    return
                }
                let msg = r.skipped.isEmpty
                    ? "\(url.lastPathComponent) couldn’t be read. Check you’re online, or open it once in its app so it downloads, then share it to Samut again."
                    : "\(url.lastPathComponent) is a Google Docs / Sheets / Slides link, not a file. In Google Drive, use ⋯ › Share & export › Save as Word / PDF, then share that."
                let a = UIAlertController(title: "Couldn’t open that file", message: msg, preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "OK", style: .default))
                var top: UIViewController? = self.bridge?.viewController ?? OrbitShell.root?.window?.rootViewController
                while let p = top?.presentedViewController { top = p }
                top?.present(a, animated: true)
                call.reject(msg)
            }
        }
    }

    @objc func beginBackground(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            var id: UIBackgroundTaskIdentifier = .invalid
            id = UIApplication.shared.beginBackgroundTask(withName: "Samut sync") {
                UIApplication.shared.endBackgroundTask(id)
            }
            call.resolve(["id": id.rawValue])
        }
    }

    @objc func endBackground(_ call: CAPPluginCall) {
        let raw = call.getInt("id") ?? UIBackgroundTaskIdentifier.invalid.rawValue
        DispatchQueue.main.async {
            let id = UIBackgroundTaskIdentifier(rawValue: raw)
            if id != .invalid { UIApplication.shared.endBackgroundTask(id) }
            call.resolve()
        }
    }

    // MARK: Device calendars (iCloud, Google, Exchange… accounts set up on the iPad)

    private var eventStore = EKEventStore()

    private static func calendarStatus() -> String {
        let s = EKEventStore.authorizationStatus(for: .event)
        if #available(iOS 17.0, *) {
            switch s {
            case .fullAccess: return "granted"
            case .notDetermined: return "prompt"
            default: return "denied"
            }
        }
        switch s {
        case .authorized: return "granted"
        case .notDetermined: return "prompt"
        default: return "denied"
        }
    }

    private static let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static func hex(_ color: CGColor?) -> String {
        guard let color = color,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let rgb = color.converted(to: space, intent: .defaultIntent, options: nil),
              let c = rgb.components, c.count >= 3 else { return "#0A84FF" }
        let v = { (x: CGFloat) in Int((max(0, min(1, x)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", v(c[0]), v(c[1]), v(c[2]))
    }

    @objc func calendarAccess(_ call: CAPPluginCall) {
        let status = OrbitNativePlugin.calendarStatus()
        guard status == "prompt", call.getBool("ask") ?? false else {
            call.resolve(["status": status])
            return
        }
        let done: (Bool, Error?) -> Void = { [weak self] _, _ in
            self?.eventStore = EKEventStore() // a store made before access was granted sees nothing
            call.resolve(["status": OrbitNativePlugin.calendarStatus()])
        }
        if #available(iOS 17.0, *) {
            eventStore.requestFullAccessToEvents(completion: done)
        } else {
            eventStore.requestAccess(to: .event, completion: done)
        }
    }

    @objc func calendars(_ call: CAPPluginCall) {
        guard OrbitNativePlugin.calendarStatus() == "granted" else { return call.reject("Calendar access is off") }
        let list: [[String: Any]] = eventStore.calendars(for: .event).map { c in
            [
                "id": c.calendarIdentifier,
                "title": c.title,
                "color": OrbitNativePlugin.hex(c.cgColor),
                "account": c.source?.title ?? "",
                "writable": c.allowsContentModifications
            ]
        }
        call.resolve(["calendars": list])
    }

    @objc func calendarEvents(_ call: CAPPluginCall) {
        guard OrbitNativePlugin.calendarStatus() == "granted" else { return call.reject("Calendar access is off") }
        let from = Date(timeIntervalSince1970: (call.getDouble("from") ?? 0) / 1000)
        let to = Date(timeIntervalSince1970: (call.getDouble("to") ?? 0) / 1000)
        var calendars: [EKCalendar]? = nil
        if let ids = call.getArray("calendarIds", String.self) {
            let picked = eventStore.calendars(for: .event).filter { ids.contains($0.calendarIdentifier) }
            if picked.isEmpty { return call.resolve(["events": []]) }
            calendars = picked
        }
        let predicate = eventStore.predicateForEvents(withStart: from, end: to, calendars: calendars)
        let day = OrbitNativePlugin.dayFormat
        let list: [[String: Any]] = eventStore.events(matching: predicate).map { e in
            var o: [String: Any] = [
                "id": e.eventIdentifier ?? "",
                "calendarId": e.calendar.calendarIdentifier,
                "title": e.title ?? "",
                "start": e.startDate.timeIntervalSince1970 * 1000,
                "end": e.endDate.timeIntervalSince1970 * 1000,
                "allDay": e.isAllDay,
                "notes": e.notes ?? "",
                "recurring": e.hasRecurrenceRules,
                "writable": e.calendar.allowsContentModifications,
                "location": e.location ?? "",
                "url": e.url?.absoluteString ?? "",
                "alerts": (e.alarms ?? []).compactMap { a in a.absoluteDate == nil ? Int((-a.relativeOffset / 60).rounded()) : nil },
            ]
            if let r = e.recurrenceRules?.first {
                o["repeat"] = OrbitNativePlugin.repeatName(r)
                if let u = r.recurrenceEnd?.endDate { o["repeatUntil"] = day.string(from: u) }
            }
            if e.isAllDay {
                // EventKit ends an all-day event at 23:59:59 of its last day; Orbit uses the next day
                o["startDay"] = day.string(from: e.startDate)
                o["endDay"] = day.string(from: Calendar.current.date(byAdding: .day, value: 1, to: e.endDate) ?? e.endDate)
            }
            return o
        }
        call.resolve(["events": list])
    }

    @objc func saveCalendarEvent(_ call: CAPPluginCall) {
        guard OrbitNativePlugin.calendarStatus() == "granted" else { return call.reject("Calendar access is off") }
        var event: EKEvent
        var span: EKSpan = .thisEvent
        if let id = call.getString("id"), !id.isEmpty {
            guard let found = eventStore.event(withIdentifier: id) else { return call.reject("That event no longer exists.") }
            event = found
            // a repeating event: the repeat you changed, and the ones after it
            if found.hasRecurrenceRules {
                span = .futureEvents
                if let occ = call.getDouble("occurrence") {
                    let at = Date(timeIntervalSince1970: occ / 1000)
                    let pred = eventStore.predicateForEvents(withStart: at.addingTimeInterval(-60), end: at.addingTimeInterval(86400 * 2), calendars: [found.calendar])
                    if let hit = eventStore.events(matching: pred).first(where: { $0.eventIdentifier == id && abs($0.startDate.timeIntervalSince(at)) < 60 }) { event = hit }
                }
            }
        } else {
            guard let cal = eventStore.calendar(withIdentifier: call.getString("calendarId") ?? "") else { return call.reject("That calendar isn’t on this \(OrbitDevice.name) any more.") }
            event = EKEvent(eventStore: eventStore)
            event.calendar = cal
        }
        event.title = call.getString("title") ?? ""
        event.notes = call.getString("notes") ?? ""
        let allDay = call.getBool("allDay") ?? false
        event.isAllDay = allDay
        if allDay {
            let day = OrbitNativePlugin.dayFormat
            guard let s = day.date(from: call.getString("startDay") ?? ""), let e = day.date(from: call.getString("endDay") ?? "") else { return call.reject("Bad date") }
            event.startDate = s
            event.endDate = e.addingTimeInterval(-1)
        } else {
            event.startDate = Date(timeIntervalSince1970: (call.getDouble("start") ?? 0) / 1000)
            event.endDate = Date(timeIntervalSince1970: (call.getDouble("end") ?? 0) / 1000)
        }
        if let loc = call.getString("location") { event.location = loc.isEmpty ? nil : loc }
        if let u = call.getString("url") { event.url = u.isEmpty ? nil : URL(string: u.contains("://") ? u : "https://" + u) }
        if let rep = call.getString("repeat") {
            let until = OrbitNativePlugin.dayFormat.date(from: call.getString("repeatUntil") ?? "").map { EKRecurrenceEnd(end: $0.addingTimeInterval(86399)) }
            event.recurrenceRules?.forEach { event.removeRecurrenceRule($0) }
            if let r = OrbitNativePlugin.repeatRule(rep, end: until) { event.addRecurrenceRule(r) }
        }
        if let al = call.getArray("alerts") as? [Any] {
            event.alarms?.forEach { event.removeAlarm($0) }
            for m in al.compactMap({ ($0 as? NSNumber)?.doubleValue }) { event.addAlarm(EKAlarm(relativeOffset: -m * 60)) }
        }
        do {
            try eventStore.save(event, span: span, commit: true)
            call.resolve(["id": event.eventIdentifier ?? ""])
        } catch {
            call.reject(error.localizedDescription)
        }
    }

    static func repeatRule(_ name: String, end: EKRecurrenceEnd?) -> EKRecurrenceRule? {
        switch name {
        case "daily": return EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: end)
        case "weekdays":
            let days = [EKWeekday.monday, .tuesday, .wednesday, .thursday, .friday].map { EKRecurrenceDayOfWeek($0) }
            return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, daysOfTheWeek: days, daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: end)
        case "weekly": return EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: end)
        case "biweekly": return EKRecurrenceRule(recurrenceWith: .weekly, interval: 2, end: end)
        case "monthly": return EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, end: end)
        case "yearly": return EKRecurrenceRule(recurrenceWith: .yearly, interval: 1, end: end)
        default: return nil
        }
    }

    static func repeatName(_ r: EKRecurrenceRule) -> String {
        switch r.frequency {
        case .daily: return "daily"
        case .weekly: return (r.daysOfTheWeek?.count ?? 0) == 5 ? "weekdays" : r.interval == 2 ? "biweekly" : "weekly"
        case .monthly: return "monthly"
        case .yearly: return "yearly"
        @unknown default: return "weekly"
        }
    }

    @objc func deleteCalendarEvent(_ call: CAPPluginCall) {
        guard OrbitNativePlugin.calendarStatus() == "granted" else { return call.reject("Calendar access is off") }
        guard let event = eventStore.event(withIdentifier: call.getString("id") ?? "") else { return call.resolve() }
        do {
            try eventStore.remove(event, span: event.hasRecurrenceRules ? .futureEvents : .thisEvent, commit: true)
            call.resolve()
        } catch {
            call.reject(error.localizedDescription)
        }
    }
}
