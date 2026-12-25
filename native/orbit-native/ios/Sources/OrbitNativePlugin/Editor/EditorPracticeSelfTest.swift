import UIKit
import PDFKit

/// the simulator's checks for tapes in the whole notebook, the practice and answer sheets, a PDF's Contents and the
/// strip of symbols, each with a picture
extension EditorViewController {
    func practiceSelfTestSteps() -> [(String, () -> Void)] {
        func after(_ s: Double, _ run: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: run) }
        /// asks again every half second until it's so (at most `tries` times)
        func until(_ tries: Int, _ ready: @escaping () -> Bool, _ then: @escaping (Bool) -> Void) {
            if ready() { then(true); return }
            if tries <= 0 { then(false); return }
            after(0.5) { until(tries - 1, ready, then) }
        }
        var steps: [(String, () -> Void)] = []
        steps.append(("practice: a lecture PDF with chapters", { [weak self] in
            guard let self = self, let first = self.config.pages.first else { return }
            let had = Set(self.config.pages.map { $0.id })
            SelfTest.busy += 1
            self.onCommand?(["cmd": "scan-pages", "pageId": first.id, "data": PracticePdf.base64, "count": 6])
            until(30, { [weak self] in (self?.config.pages.count ?? 0) >= had.count + 6 }) { [weak self] ok in
                SelfTest.busy -= 1
                PracticePdf.pages = (self?.config.pages ?? []).map { $0.id }.filter { !had.contains($0) }
                SelfTest.log(ok && PracticePdf.pages.count == 6 ? "practice pdf PASS" : "practice pdf FAIL (\(PracticePdf.pages.count) pages)")
            }
        }))
        steps.append(("practice: tapes on every page, one undo", { [weak self] in
            guard let self = self, PracticePdf.pages.count == 6 else { SelfTest.log("every tape FAIL (no pages)"); return }
            var st = WashiStyle()
            st.width = 34
            st.opacity = 0.5
            self.washiStyleRaw = st
            // over "Answer 1" and "Answer 2"
            for id in PracticePdf.pages.prefix(2) {
                guard let v = self.pageViews.first(where: { $0.page.id == id }) else { continue }
                self.addWashi(page: v, from: CGPoint(x: 30, y: 124), to: CGPoint(x: 220, y: 124))
            }
            func opened() -> Int { self.model.objects.values.filter { $0.isTape && !$0.locked && ($0.data["revealed"] as? Bool ?? false) }.count }
            func all() -> Int { self.model.objects.values.filter { $0.isTape && !$0.locked }.count }
            self.setEveryTape(revealed: true)
            let a = opened(), n = all()
            self.setEveryTape(revealed: false)
            let b = opened()
            self.model.undo()
            let c = opened()
            self.model.redo()
            let d = opened()
            let ok = n >= 2 && a == n && b == 0 && c == n && d == 0
            SelfTest.log(ok ? "every tape PASS (\(n) tapes, one step in Undo)" : "every tape FAIL (\(n) tapes; open \(a), covered \(b), undone \(c), again \(d))")
            self.setTapeTool()
            if let i = self.config.pages.firstIndex(where: { $0.id == PracticePdf.pages[0] }) { self.go(to: i, animated: false) }
            after(1.2) { SelfTest.picture("tapes-every-page") }
        }))
        steps.append(("practice: export covered, then without tapes", { [weak self] in
            guard let self = self, PracticePdf.pages.count == 6 else { SelfTest.log("export tapes FAIL (no pages)"); return }
            func tapes() -> String {
                let l = self.model.objects.values.filter { $0.isTape }
                return l.map { "\($0.id)\($0.data["revealed"] as? Bool ?? false)" }.sorted().joined()
            }
            // (one opened: "covered" covers it in the file, and it stays open here)
            if let page = self.pageViews.first(where: { $0.page.id == PracticePdf.pages[0] }) { self.toggleTape(page, CGPoint(x: 100, y: 124)) }
            let before = tapes()
            SelfTest.busy += 1
            var over = false
            func end(_ s: String) {
                guard !over else { return }
                over = true
                SelfTest.busy -= 1
                SelfTest.log(s)
            }
            after(36) { end("export tapes FAIL (no file)") }
            self.openExport(selected: Array(PracticePdf.pages.prefix(3)))
            after(1.6) { [weak self] in
                guard let sheet = self?.presentedViewController as? ExportController else { end("export tapes FAIL (no sheet)"); return }
                sheet.selfTestMake("covered") { [weak sheet] url in
                    guard let sheet = sheet else { return }
                    let doc = PDFDocument(url: url)
                    let words: [String] = (0..<3).map { (i: Int) -> String in doc?.page(at: i)?.string ?? "" }
                    let hidden = doc?.pageCount == 3 && !words[0].contains("Answer") && !words[1].contains("Answer")
                    let kept = words[2].contains("Answer 3")
                    PracticePdf.keep(doc?.page(at: 0), "export-practice")
                    SelfTest.picture("export-tapes")
                    after(0.5) {
                        sheet.selfTestMake("removed") { url in
                            let doc = PDFDocument(url: url)
                            let seen = doc?.page(at: 0)?.string?.contains("Answer 1") ?? false
                            PracticePdf.keep(doc?.page(at: 0), "export-answers")
                            let same = tapes() == before
                            let ok = hidden && kept && seen && same
                            end(ok ? "export tapes PASS (nothing to read under a covered tape, the notebook as it was)" : "export tapes FAIL (hidden \(hidden), other page kept \(kept), answers \(seen), notebook the same \(same))")
                        }
                    }
                }
            }
        }))
        steps.append(("practice: contents follow the pages", {
            // six slides: two swapped, one deleted, one turned (a copy in its own file), and a second PDF
            func page(_ id: String, _ file: String, _ index: Int, from: Int? = nil) -> EdPage? {
                var d: [String: Any] = ["id": id, "kind": "pdf", "fileId": file, "index": index]
                if let f = from { d["from"] = ["fileId": "A", "index": f] as [String: Any] }
                return EdPage(d, docId: "t")
            }
            guard let data = Data(base64Encoded: PracticePdf.base64), let doc = PDFDocument(data: data) else { SelfTest.log("contents rows FAIL (no pdf)"); return }
            let read = PdfOutline.read(doc)
            let levels = read.list.map { $0.level }
            let points = read.list.map { $0.index ?? -1 }
            let list: [EdPage?] = [page("b", "A", 1), page("a", "A", 0), page("d", "turned", 0, from: 3), page("e", "A", 4), page("f", "A", 5), page("x", "B", 0)]
            let pages: [EdPage] = list.compactMap { $0 }
            let one = PdfOutline.rows(pages, chapters: ["A": read], names: [:])
            let titles = one.map { $0.title }
            let to = one.map { $0.page ?? -1 }
            let two = PdfOutline.rows(pages, chapters: ["A": read, "B": read], names: ["B": "Second"])
            let none = PdfOutline.rows(pages, chapters: ["A": PdfChapters()], names: [:])
            let readOk = levels == [0, 1, 2, 1, 0, 1, 1] && points == [0, 1, 2, 3, -1, 4, 5]
            let rowsOk = titles == ["Autonomic drugs", "Beta blockers", "Muscarinic drugs", "ยาต้านฮิสตามีน", "Antihistamines", "Loratadine"] && to == [1, 0, 2, 3, 3, 4]
            let twoOk = two.count == 6 + 2 + 1 && two.contains(ContentsRow(title: "Second", level: 0, page: nil)) && two.last?.page == 5
            SelfTest.log(readOk && rowsOk && twoOk && none.isEmpty ? "contents rows PASS" : "contents rows FAIL (levels \(levels), pages \(points), rows \(titles) \(to), two PDFs \(two.count), none \(none.count))")
        }))
        steps.append(("practice: contents in the pages panel", { [weak self] in
            guard let self = self, PracticePdf.pages.count == 6 else { SelfTest.log("contents FAIL (no pages)"); return }
            if self.sidebar == nil { self.togglePageList() }
            SelfTest.busy += 1
            until(16, { [weak self] in self?.sidebar?.contents.lines.count == 7 }) { [weak self] ok in
                guard let self = self, ok, let panel = self.sidebar, let base = self.config.pages.firstIndex(where: { $0.id == PracticePdf.pages[0] }) else {
                    SelfTest.busy -= 1
                    SelfTest.log("contents FAIL (\(self?.sidebar?.contents.lines.count ?? -1) lines)")
                    return
                }
                panel.showContents()
                self.view.layoutIfNeeded()
                let c = panel.contents
                c.tableView(c, didSelectRowAt: IndexPath(row: 3, section: 0))
                let y = self.pageViews[base + 3].frame.minY * self.scroll.zoomScale - self.scroll.contentInset.top
                let there = abs(self.scroll.contentOffset.y - y) < 2 && c.here == 3
                let shown = panel.tab == 2 && !c.isHidden && panel.frame.width > 200
                after(0.8) { [weak self] in
                    SelfTest.picture("contents")
                    // the second slide to the end: its line follows
                    self?.onCommand?(["cmd": "page-move", "pageId": PracticePdf.pages[1], "to": 99])
                    let last = (self?.config.pages.count ?? 1) - 1
                    until(16, { [weak self] in self?.sidebar?.contents.lines.first(where: { $0.title == "Beta blockers" })?.page == last }) { moved in
                        SelfTest.busy -= 1
                        let ok = there && shown && moved
                        SelfTest.log(ok ? "contents PASS (goes to the slide, follows a moved page)" : "contents FAIL (went there \(there), shown \(shown), followed \(moved))")
                    }
                }
            }
        }))
        steps.append(("practice: the lecture goes again", { [weak self] in
            guard let self = self, PracticePdf.pages.count == 6 else { return }
            let left = self.config.pages.count - 6
            SelfTest.busy += 1
            self.model.flush()
            self.onCommand?(["cmd": "pages-delete", "pageIds": PracticePdf.pages])
            until(16, { [weak self] in self?.config.pages.count == left && self?.sidebar?.contents.lines.isEmpty ?? false }) { [weak self] ok in
                SelfTest.busy -= 1
                let back = self?.sidebar?.tab == 0
                SelfTest.log(ok && back ? "contents gone PASS (no chapters, no tab)" : "contents gone FAIL (gone \(ok), back to Pages \(back))")
                PagePanel.lastTab = 0
                if self?.sidebar != nil { self?.togglePageList() }
                self?.go(to: 0, animated: false)
            }
        }))
        steps.append(("symbols while typing", { [weak self] in self?.selfTestSymbols() }))
        return steps
    }

    private func selfTestSymbols() {
        guard let page = pageViews.first else { SelfTest.log("symbols FAIL (no page)"); return }
        let wasOpen = EditorViewController.symbolsOpen
        let wasRecent = TextSymbols.recent
        EditorViewController.symbolsOpen = false
        TextSymbols.recent = []
        setTool(.text)
        let now = isoNow(), id = newId()
        let data: [String: Any] = ["variant": "text", "text": "ยา 5 ", "fontSize": 24.0, "color": "#1d1d1f", "fill": "", "align": "left", "bold": true]
        addObjects([["id": id, "ownerId": page.page.ownerId, "type": "text", "x": 80.0, "y": 180.0, "width": 420.0, "height": 40.0, "rotation": 0, "z": 40, "locked": false,
                     "data": data, "createdAt": now, "updatedAt": now]])
        beginTextEditing(id)
        guard let tv = textView else { SelfTest.log("symbols FAIL (no text box)"); return }
        tv.selectedRange = NSRange(location: (tv.text as NSString).length, length: 0)
        toggleSymbols()
        let shown = symbolStrip != nil
        for s in ["µg", "→"] { insertSymbol(s) }
        // typed with Raised on, the way a key arrives (a space ends it)
        func key(_ s: String) {
            let r = tv.selectedRange
            if textDelegate.textView(tv, shouldChangeTextIn: r, replacementText: s) { tv.insertText(s) }
        }
        for s in [" ", "C", "a"] { key(s) }
        shiftSymbols(1)
        for s in ["2", "+", " ", "2", "H", "2"] { key(s) }
        let ended = symbolShift == 0
        // the last 2 selected and lowered, off and on again
        let end = (tv.text as NSString).length
        tv.selectedRange = NSRange(location: end - 1, length: 1)
        shiftSymbols(-1)
        let low = tv.text.hasSuffix("H₂")
        shiftSymbols(-1)
        let back = tv.text.hasSuffix("H2")
        shiftSymbols(-1)
        tv.selectedRange = NSRange(location: end, length: 0)
        let first = Array(TextSymbols.ordered().prefix(2)) == ["→", "µg"]
        SelfTest.busy += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            guard let self = self else { SelfTest.busy -= 1; return }
            SelfTest.picture("symbols")
            let inView = self.symbolStrip.map { self.view.bounds.contains($0.frame) } ?? false
            self.endTextEditing()
            let d = self.model.objects[id]?.data ?? [:]
            let text = d["text"] as? String ?? ""
            // (the symbols come from another font: that must not have changed the box's bold)
            let spans = (d["spans"] as? [[String: Any]]) ?? []
            let plain = spans.allSatisfy { (sp: [String: Any]) -> Bool in num(sp["e"], 99) <= 3 }
            let words = text == "ยา 5 µg→ Ca²⁺ 2H₂"
            let gone = self.symbolStrip == nil
            let ok = shown && inView && ended && low && back && first && plain && words && gone
            SelfTest.log(ok ? "symbols PASS (\(text))" : "symbols FAIL (\(text); strip \(shown) \(inView) \(gone), ended \(ended), lowered \(low) \(back), recent first \(first), styles kept \(plain))")
            EditorViewController.symbolsOpen = wasOpen
            TextSymbols.recent = wasRecent
            // and in an exported file
            self.openExport(selected: [page.page.id])
            var over = false
            func finish(_ s: String) {
                guard !over else { return }
                over = true
                SelfTest.busy -= 1
                SelfTest.log(s)
                self.model.commit([(id, nil)])
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { finish("symbols export FAIL (no file)") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                guard let sheet = self?.presentedViewController as? ExportController else { finish("symbols export FAIL (no sheet)"); return }
                sheet.selfTestMake("as") { url in
                    let doc = PDFDocument(url: url)
                    PracticePdf.keep(doc?.page(at: 0), "export-symbols")
                    finish(doc?.pageCount == 1 ? "symbols export PASS" : "symbols export FAIL")
                }
            }
        }
    }
}

/// six slides ("Slide 1: …", "Answer 1"…) with nested chapters: one by an action, one in Thai without a page of its own
enum PracticePdf {
    static var pages: [String] = []

    /// an exported page, for the workflow to collect
    static func keep(_ page: PDFPage?, _ name: String) {
        guard let page = page else { return }
        let b = page.bounds(for: .mediaBox)
        let img = PdfDrawLock.with { page.thumbnail(of: CGSize(width: b.width * 1.5, height: b.height * 1.5), for: .mediaBox) }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("tour", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? img.jpegData(compressionQuality: 0.85)?.write(to: dir.appendingPathComponent(name + ".jpg"))
    }

    static let base64 = "JVBERi0xLjMKJeLjz9MKMSAwIG9iago8PAovUHJvZHVjZXIgKHB5cGRmKQo+PgplbmRvYmoKMiAwIG9iago8PAovVHlwZSAvUGFnZXMKL0NvdW50IDYKL0tpZHMgWyA0IDAgUiA4IDAgUiAxMCAwIFIgMTIgMCBSIDE0IDAgUiAxNiAwIFIgXQo+PgplbmRvYmoKMyAwIG9iago8PAovVHlwZSAvQ2F0YWxvZwovUGFnZXMgMiAwIFIKL091dGxpbmVzIDE4IDAgUgo+PgplbmRvYmoKNCAwIG9iago8PAovQ29udGVudHMgNSAwIFIKL01lZGlhQm94IFsgMCAwIDQ4MCAyNzAgXQovUmVzb3VyY2VzIDw8Ci9Gb250IDYgMCBSCi9Qcm9jU2V0IFsgL1BERiAvVGV4dCAvSW1hZ2VCIC9JbWFnZUMgL0ltYWdlSSBdCj4+Ci9Sb3RhdGUgMAovVHJhbnMgPDwKPj4KL1R5cGUgL1BhZ2UKL1BhcmVudCAyIDAgUgo+PgplbmRvYmoKNSAwIG9iago8PAovRmlsdGVyIFsgL0FTQ0lJODVEZWNvZGUgL0ZsYXRlRGVjb2RlIF0KL0xlbmd0aCAxNTQKPj4Kc3RyZWFtCkdhcnAjMGIvZSMoXjhsaTtiVyNgWV0mP2JCU1ZGRkc1YUUjMWAuI0FPRWMwdVAiOSg9YD4icWAzJkolJUUlcGpIT040TFBBLSJjNVp0MC9icXRWMUJycUE4YF87VXMmLDNlNDo8Jk5CLk42ZVpvQFQtMXRqKSVuLEdBT3FtMjFhS1shPlc9VmQxM0BrN2dqay4lPlY7QCtUfj4KZW5kc3RyZWFtCmVuZG9iago2IDAgb2JqCjw8Ci9GMSA3IDAgUgo+PgplbmRvYmoKNyAwIG9iago8PAovQmFzZUZvbnQgL0hlbHZldGljYQovRW5jb2RpbmcgL1dpbkFuc2lFbmNvZGluZwovTmFtZSAvRjEKL1N1YnR5cGUgL1R5cGUxCi9UeXBlIC9Gb250Cj4+CmVuZG9iago4IDAgb2JqCjw8Ci9Db250ZW50cyA5IDAgUgovTWVkaWFCb3ggWyAwIDAgNDgwIDI3MCBdCi9SZXNvdXJjZXMgPDwKL0ZvbnQgNiAwIFIKL1Byb2NTZXQgWyAvUERGIC9UZXh0IC9JbWFnZUIgL0ltYWdlQyAvSW1hZ2VJIF0KPj4KL1JvdGF0ZSAwCi9UcmFucyA8PAo+PgovVHlwZSAvUGFnZQovUGFyZW50IDIgMCBSCj4+CmVuZG9iago5IDAgb2JqCjw8Ci9GaWx0ZXIgWyAvQVNDSUk4NURlY29kZSAvRmxhdGVEZWNvZGUgXQovTGVuZ3RoIDE1Mgo+PgpzdHJlYW0KR2FycCNZbiJUSChlPSwwOk44aTRGb1MnUSQhV2xRZm1HRzw+bVhcdDxvV2RAMjo5QmBMLDhgcStKP0dLIi9SZzIkNW46XjBvdSppTkckLzxqbFw6XWdbQW8jQF9iPUcpXmJJWUVfPXVRMS1ILWZsVVEoakQpXUc7cGhbbUprSHQqJy49U2hlaFJ1Z0ZOPCQ3QyFmQUhNfj4KZW5kc3RyZWFtCmVuZG9iagoxMCAwIG9iago8PAovQ29udGVudHMgMTEgMCBSCi9NZWRpYUJveCBbIDAgMCA0ODAgMjcwIF0KL1Jlc291cmNlcyA8PAovRm9udCA2IDAgUgovUHJvY1NldCBbIC9QREYgL1RleHQgL0ltYWdlQiAvSW1hZ2VDIC9JbWFnZUkgXQo+PgovUm90YXRlIDAKL1RyYW5zIDw8Cj4+Ci9UeXBlIC9QYWdlCi9QYXJlbnQgMiAwIFIKPj4KZW5kb2JqCjExIDAgb2JqCjw8Ci9GaWx0ZXIgWyAvQVNDSUk4NURlY29kZSAvRmxhdGVEZWNvZGUgXQovTGVuZ3RoIDE1Mgo+PgpzdHJlYW0KR2FycCNZbVM/JShlKkRzOk44akhXND5KMkZBcFEuNjFCQClkMGBNIjgwISMqWW5sXWNFZVpBdF9Wbj5LRXNpcHNeKF4oaSd1YDRDSGFacmFoXy4vWFc6biEwSlZYZykqN2NsKlZWQHBqWD5sSUIuJlNccVM+T3BaUnVLLHBSJE40VWBAbltmVCEsIiY3S0NzWFxkXisxfj4KZW5kc3RyZWFtCmVuZG9iagoxMiAwIG9iago8PAovQ29udGVudHMgMTMgMCBSCi9NZWRpYUJveCBbIDAgMCA0ODAgMjcwIF0KL1Jlc291cmNlcyA8PAovRm9udCA2IDAgUgovUHJvY1NldCBbIC9QREYgL1RleHQgL0ltYWdlQiAvSW1hZ2VDIC9JbWFnZUkgXQo+PgovUm90YXRlIDAKL1RyYW5zIDw8Cj4+Ci9UeXBlIC9QYWdlCi9QYXJlbnQgMiAwIFIKPj4KZW5kb2JqCjEzIDAgb2JqCjw8Ci9GaWx0ZXIgWyAvQVNDSUk4NURlY29kZSAvRmxhdGVEZWNvZGUgXQovTGVuZ3RoIDE1Ngo+PgpzdHJlYW0KR2FycCMwYWJjXyY0IlcsVnRkKm5MY2FvRkJXJU0nWElLWz4tSF8zO1l0T1RfQExTWERqcWtkV0sjOGFBNk8qaitGVjtXJjJhZjE4QzV1PWdoZXRdLi9YPz9hUjBbcVtrSEt1Y2pWYU8naC9PS1ZcPklwITVhLXFMMCFQWWlTO0IiWVpNYyMqSWA2YC0/WXIsQiE2I25tMihPQ34+CmVuZHN0cmVhbQplbmRvYmoKMTQgMCBvYmoKPDwKL0NvbnRlbnRzIDE1IDAgUgovTWVkaWFCb3ggWyAwIDAgNDgwIDI3MCBdCi9SZXNvdXJjZXMgPDwKL0ZvbnQgNiAwIFIKL1Byb2NTZXQgWyAvUERGIC9UZXh0IC9JbWFnZUIgL0ltYWdlQyAvSW1hZ2VJIF0KPj4KL1JvdGF0ZSAwCi9UcmFucyA8PAo+PgovVHlwZSAvUGFnZQovUGFyZW50IDIgMCBSCj4+CmVuZG9iagoxNSAwIG9iago8PAovRmlsdGVyIFsgL0FTQ0lJODVEZWNvZGUgL0ZsYXRlRGVjb2RlIF0KL0xlbmd0aCAxNTUKPj4Kc3RyZWFtCkdhcnAjWW1TPyUnTDonWj9aQVNZVzouXSlkJmhtcERTQDIoTj5RQGJSIkUoK2VxLjE0bVZtclYjX0VRIixoTyFYSzsmamZUdF42UU9oRmNUR08qUl5DJGdAVjgmPlgvIkE/czY/K15CMS9UJ3E5NGRRKTtATGN0MDRnO29EZSVzTVgrJkRqZUNORmNULWQ7ZGVIMzdRXS5lV34+CmVuZHN0cmVhbQplbmRvYmoKMTYgMCBvYmoKPDwKL0NvbnRlbnRzIDE3IDAgUgovTWVkaWFCb3ggWyAwIDAgNDgwIDI3MCBdCi9SZXNvdXJjZXMgPDwKL0ZvbnQgNiAwIFIKL1Byb2NTZXQgWyAvUERGIC9UZXh0IC9JbWFnZUIgL0ltYWdlQyAvSW1hZ2VJIF0KPj4KL1JvdGF0ZSAwCi9UcmFucyA8PAo+PgovVHlwZSAvUGFnZQovUGFyZW50IDIgMCBSCj4+CmVuZG9iagoxNyAwIG9iago8PAovRmlsdGVyIFsgL0FTQ0lJODVEZWNvZGUgL0ZsYXRlRGVjb2RlIF0KL0xlbmd0aCAxNTEKPj4Kc3RyZWFtCkdhcnAjWW1RKFoqKEtKU1ZgODBEZl9vXVMkYWdgJWpPWD43LF1AKGRKZCZsO0EzcW4jQi9tZSkzI25CNUQ7ZiNBY1UmXGJUb11NXFVwK1w3NSg8SytcYzcqJjZ1W0Q2WWEzaSRkRj0idFReN0khPFJqZzFmJTsidC8xYU1dcDQiV0lZQkIzJ0BpQy4ySkYhX2VFW2Ekfj4KZW5kc3RyZWFtCmVuZG9iagoxOCAwIG9iago8PAovVHlwZSAvT3V0bGluZXMKL0ZpcnN0IDIyIDAgUgovTGFzdCAyNSAwIFIKL0NvdW50IDIKPj4KZW5kb2JqCjE5IDAgb2JqCjw8Ci9UaXRsZSAoUHJvcHJhbm9sb2wpCi9EZXN0IFsgMTAgMCBSIC9GaXQgXQovUGFyZW50IDIwIDAgUgo+PgplbmRvYmoKMjAgMCBvYmoKPDwKL1RpdGxlIChCZXRhIGJsb2NrZXJzKQovRGVzdCBbIDggMCBSIC9GaXQgXQovRmlyc3QgMTkgMCBSCi9MYXN0IDE5IDAgUgovQ291bnQgMQovUGFyZW50IDIyIDAgUgovTmV4dCAyMSAwIFIKPj4KZW5kb2JqCjIxIDAgb2JqCjw8Ci9UaXRsZSAoTXVzY2FyaW5pYyBkcnVncykKL0EgPDwKL1MgL0dvVG8KL0QgWyAxMiAwIFIgL0ZpdCBdCj4+Ci9QYXJlbnQgMjIgMCBSCi9QcmV2IDIwIDAgUgo+PgplbmRvYmoKMjIgMCBvYmoKPDwKL1RpdGxlIChBdXRvbm9taWMgZHJ1Z3MpCi9EZXN0IFsgNCAwIFIgL0ZpdCBdCi9GaXJzdCAyMCAwIFIKL0xhc3QgMjEgMCBSCi9Db3VudCAyCi9QYXJlbnQgMTggMCBSCi9OZXh0IDI1IDAgUgo+PgplbmRvYmoKMjMgMCBvYmoKPDwKL1RpdGxlIChBbnRpaGlzdGFtaW5lcykKL0Rlc3QgWyAxNCAwIFIgL0ZpdCBdCi9QYXJlbnQgMjUgMCBSCi9OZXh0IDI0IDAgUgo+PgplbmRvYmoKMjQgMCBvYmoKPDwKL1RpdGxlIChMb3JhdGFkaW5lKQovRGVzdCBbIDE2IDAgUiAvRml0IF0KL1BhcmVudCAyNSAwIFIKL1ByZXYgMjMgMCBSCj4+CmVuZG9iagoyNSAwIG9iago8PAovVGl0bGUgKFwzNzZcMzc3XDAxNlwwNDJcMDE2MlwwMTZcMDI1XDAxNklcMDE2MlwwMTZcMDMxXDAxNlwwNTZcMDE2NFwwMTZcMDUyXDAxNlwwMjVcMDE2MlwwMTZcMDQxXDAxNjVcMDE2XDAzMSkKL0ZpcnN0IDIzIDAgUgovTGFzdCAyNCAwIFIKL0NvdW50IDIKL1BhcmVudCAxOCAwIFIKL1ByZXYgMjIgMCBSCj4+CmVuZG9iagp4cmVmCjAgMjYKMDAwMDAwMDAwMCA2NTUzNSBmIAowMDAwMDAwMDE1IDAwMDAwIG4gCjAwMDAwMDAwNTQgMDAwMDAgbiAKMDAwMDAwMDE0NyAwMDAwMCBuIAowMDAwMDAwMjEzIDAwMDAwIG4gCjAwMDAwMDA0MDIgMDAwMDAgbiAKMDAwMDAwMDY0NyAwMDAwMCBuIAowMDAwMDAwNjc4IDAwMDAwIG4gCjAwMDAwMDA3ODUgMDAwMDAgbiAKMDAwMDAwMDk3NCAwMDAwMCBuIAowMDAwMDAxMjE3IDAwMDAwIG4gCjAwMDAwMDE0MDggMDAwMDAgbiAKMDAwMDAwMTY1MiAwMDAwMCBuIAowMDAwMDAxODQzIDAwMDAwIG4gCjAwMDAwMDIwOTEgMDAwMDAgbiAKMDAwMDAwMjI4MiAwMDAwMCBuIAowMDAwMDAyNTI5IDAwMDAwIG4gCjAwMDAwMDI3MjAgMDAwMDAgbiAKMDAwMDAwMjk2MyAwMDAwMCBuIAowMDAwMDAzMDM3IDAwMDAwIG4gCjAwMDAwMDMxMTcgMDAwMDAgbiAKMDAwMDAwMzI0NyAwMDAwMCBuIAowMDAwMDAzMzYwIDAwMDAwIG4gCjAwMDAwMDM0OTIgMDAwMDAgbiAKMDAwMDAwMzU4OCAwMDAwMCBuIAowMDAwMDAzNjgwIDAwMDAwIG4gCnRyYWlsZXIKPDwKL1NpemUgMjYKL1Jvb3QgMyAwIFIKL0luZm8gMSAwIFIKPj4Kc3RhcnR4cmVmCjM4NzgKJSVFT0YK"
}
