import UIKit

// MARK: lists in text boxes: "• " bullets or "1. " numbers at the start of lines

extension EditorViewController {
    static let bullet = "• "
    static func listPrefix(_ line: String) -> (String, Int?)? {
        if line.hasPrefix(bullet) { return (bullet, nil) }
        let digits = line.prefix { $0.isNumber }
        if !digits.isEmpty, line.dropFirst(digits.count).hasPrefix(". "), let n = Int(digits) { return ("\(n). ", n) }
        return nil
    }

    /// the list buttons: put the lines you're on into a list, or take them out
    func toggleTextList(numbered: Bool) {
        guard let tv = textView else { showToast("Tap into a text box, then choose a list"); return }
        let ns = tv.text as NSString
        let lines = ns.lineRange(for: tv.selectedRange)
        var parts = ns.substring(with: lines).components(separatedBy: "\n")
        let trailing = parts.last == "" && parts.count > 1
        if trailing { parts.removeLast() }
        let already = parts.allSatisfy { l in
            guard let p = EditorViewController.listPrefix(l) else { return false }
            return numbered ? p.1 != nil : p.1 == nil
        }
        var n = 0
        let out = parts.map { l -> String in
            var body = l
            if let p = EditorViewController.listPrefix(l) { body = String(l.dropFirst(p.0.count)) }
            if already { return body }
            n += 1
            return (numbered ? "\(n). " : EditorViewController.bullet) + body
        }.joined(separator: "\n") + (trailing ? "\n" : "")
        replaceInTextView(tv, range: lines, with: out)
        tv.selectedRange = NSRange(location: lines.location + (out as NSString).length - (trailing ? 1 : 0), length: 0)
    }

    /// Return inside a list: the next item gets the next bullet / number; on an empty item the list ends
    func continueList(_ tv: UITextView, at range: NSRange) -> Bool {
        let ns = tv.text as NSString
        guard range.location <= ns.length else { return false }
        let lineR = ns.lineRange(for: NSRange(location: range.location, length: 0))
        let line = ns.substring(with: lineR).trimmingCharacters(in: CharacterSet.newlines)
        guard let p = EditorViewController.listPrefix(line) else { return false }
        if line == p.0 || line == p.0.trimmingCharacters(in: .whitespaces) {
            // empty item: end the list (the bullet goes, the line stays)
            replaceInTextView(tv, range: NSRange(location: lineR.location, length: (p.0 as NSString).length), with: "")
            tv.selectedRange = NSRange(location: lineR.location, length: 0)
            return true
        }
        let next = p.1.map { "\($0 + 1). " } ?? EditorViewController.bullet
        replaceInTextView(tv, range: range, with: "\n" + next)
        tv.selectedRange = NSRange(location: range.location + 1 + (next as NSString).length, length: 0)
        return true
    }

    /// change the text being typed the way typing would (so the box saves and grows)
    func replaceInTextView(_ tv: UITextView, range: NSRange, with s: String) {
        if let start = tv.position(from: tv.beginningOfDocument, offset: range.location),
           let end = tv.position(from: start, offset: range.length),
           let r = tv.textRange(from: start, to: end) {
            tv.replace(r, withText: s)
        }
    }
}
