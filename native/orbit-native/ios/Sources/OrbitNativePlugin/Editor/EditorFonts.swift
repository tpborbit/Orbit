import UIKit
import CoreText
import UniformTypeIdentifiers

/// Fonts for text boxes: Orbit's own list, every font on this iPad (system and installed ones), and font files
/// you import (.ttf / .otf) — searchable. A chosen iPad or imported font is saved as "ps:<its PostScript name>".
enum OrbitFonts {
    /// imported font files live here and are registered each time the app opens
    static var folder: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OrbitFonts", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private static var loaded = false
    /// fonts used lately, newest first (the Text panel's top row)
    static var recent: [String] { UserDefaults.standard.stringArray(forKey: "orbit-font-recent") ?? [] }
    static func used(_ key: String) { UserDefaults.standard.set(Array(([key] + recent.filter { $0 != key }).prefix(6)), forKey: "orbit-font-recent") }
    /// PostScript names of the fonts you imported
    static var imported: [String] {
        get { UserDefaults.standard.stringArray(forKey: "orbit-imported-fonts") ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "orbit-imported-fonts") }
    }

    static func registerImported() {
        guard !loaded else { return }
        loaded = true
        for u in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil)
        }
    }

    /// copies a font file in and registers it; returns its PostScript names
    static func importFile(_ url: URL) -> [String] {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        let dest = folder.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.removeItem(at: dest)
        guard (try? FileManager.default.copyItem(at: url, to: dest)) != nil else { return [] }
        guard let descs = CTFontManagerCreateFontDescriptorsFromURL(dest as CFURL) as? [CTFontDescriptor], !descs.isEmpty else {
            try? FileManager.default.removeItem(at: dest)
            return []
        }
        CTFontManagerRegisterFontsForURL(dest as CFURL, .process, nil)
        let names = descs.compactMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String }
        imported = Array(Set(imported + names)).sorted()
        return names
    }

    /// a font key's name to show ("System", "Georgia", "My Font")
    static func label(_ key: String?) -> String {
        let k = key ?? "sans"
        if let n = EditorViewController.fontNames.first(where: { $0.0 == k }) { return n.1 }
        if k.hasPrefix("ps:") {
            let ps = String(k.dropFirst(3))
            return UIFont(name: ps, size: 12)?.familyName ?? ps
        }
        return "System"
    }

    /// every font family on this iPad, with the face to use for it (regular if there is one)
    static func families() -> [(family: String, ps: String)] {
        registerImported()
        return UIFont.familyNames.sorted().compactMap { fam in
            let faces = UIFont.fontNames(forFamilyName: fam)
            guard !faces.isEmpty else { return nil }
            let pick = faces.first { $0.hasSuffix("-Regular") || $0 == fam.replacingOccurrences(of: " ", with: "") } ?? faces.sorted { $0.count < $1.count }.first!
            return (fam, pick)
        }
    }
}

/// Font: search, Orbit's fonts, imported ones, every font on the iPad; Import font… adds a .ttf / .otf
final class FontPickerController: UITableViewController, UISearchResultsUpdating, UIDocumentPickerDelegate {
    private let current: String
    private let pick: (String) -> Void
    private var q = ""
    private var sections: [(String, [(key: String, label: String, font: UIFont)])] = []

    init(current: String?, pick: @escaping (String) -> Void) {
        self.current = current ?? "sans"
        self.pick = pick
        super.init(style: .insetGrouped)
        title = "Font"
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "f")
        tableView.accessibilityIdentifier = "font-picker"
        let sc = UISearchController(searchResultsController: nil)
        sc.searchResultsUpdater = self
        sc.obscuresBackgroundDuringPresentation = false
        sc.searchBar.placeholder = "Search fonts"
        navigationItem.searchController = sc
        navigationItem.hidesSearchBarWhenScrolling = false
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        let imp = UIBarButtonItem(title: "Import font…", image: UIImage(systemName: "square.and.arrow.down"), primaryAction: UIAction { [weak self] _ in self?.importFont() })
        imp.accessibilityIdentifier = "font-import"
        navigationItem.rightBarButtonItem = imp
        rebuild()
    }

    private func rebuild() {
        OrbitFonts.registerImported()
        let match: (String) -> Bool = { [q] s in q.isEmpty || s.localizedCaseInsensitiveContains(q) }
        var out: [(String, [(key: String, label: String, font: UIFont)])] = []
        let orbit = EditorViewController.fontNames.filter { match($0.1) }.map { (key: $0.0, label: $0.1, font: EditorViewController.uiFont($0.0, size: 19, bold: false, italic: false)) }
        if !orbit.isEmpty { out.append(("Samut", orbit)) }
        let imp = OrbitFonts.imported.compactMap { ps -> (key: String, label: String, font: UIFont)? in
            guard let f = UIFont(name: ps, size: 19), match(f.familyName) || match(ps) else { return nil }
            return (key: "ps:" + ps, label: f.familyName == ps ? ps : "\(f.familyName) · \(ps)", font: f)
        }
        if !imp.isEmpty { out.append(("Imported", imp)) }
        let ipad = OrbitFonts.families().filter { match($0.family) }.compactMap { x -> (key: String, label: String, font: UIFont)? in
            guard let f = UIFont(name: x.ps, size: 19) else { return nil }
            return (key: "ps:" + x.ps, label: x.family, font: f)
        }
        if !ipad.isEmpty { out.append(("On this \(OrbitDevice.name)", ipad)) }
        sections = out
        tableView.reloadData()
    }

    func updateSearchResults(for searchController: UISearchController) {
        q = searchController.searchBar.text?.trimmingCharacters(in: .whitespaces) ?? ""
        rebuild()
    }

    override func numberOfSections(in tableView: UITableView) -> Int { max(1, sections.count) }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection s: Int) -> Int { sections.isEmpty ? 1 : sections[s].1.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection s: Int) -> String? { sections.isEmpty ? nil : sections[s].0 }
    override func tableView(_ tableView: UITableView, titleForFooterInSection s: Int) -> String? {
        s == max(1, sections.count) - 1 ? "Import a .ttf or .otf file to write with your own font. Fonts installed on the \(OrbitDevice.name) (Settings → General → Fonts) show here too." : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = tableView.dequeueReusableCell(withIdentifier: "f", for: ip)
        var cfg = c.defaultContentConfiguration()
        if sections.isEmpty {
            cfg.text = "No fonts match"
            cfg.textProperties.color = .secondaryLabel
            c.accessoryType = .none
        } else {
            let r = sections[ip.section].1[ip.row]
            cfg.text = r.label
            cfg.textProperties.font = r.font
            // Thai too: you see how both look
            cfg.secondaryText = "Aa กขค 123"
            cfg.secondaryTextProperties.font = r.font.withSize(14)
            cfg.secondaryTextProperties.color = .secondaryLabel
            c.accessoryType = r.key == current ? .checkmark : .none
        }
        c.contentConfiguration = cfg
        return c
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        guard !sections.isEmpty else { return }
        pick(sections[ip.section].1[ip.row].key)
        dismiss(animated: true)
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt ip: IndexPath) -> UISwipeActionsConfiguration? {
        guard !sections.isEmpty, sections[ip.section].0 == "Imported" else { return nil }
        let key = sections[ip.section].1[ip.row].key
        return UISwipeActionsConfiguration(actions: [UIContextualAction(style: .destructive, title: "Remove") { [weak self] _, _, done in
            OrbitFonts.imported.removeAll { "ps:" + $0 == key }
            self?.rebuild()
            done(true)
        }])
    }

    private func importFont() {
        let types = ["public.truetype-ttf-font", "public.opentype-font", "public.font", "public.truetype-collection-font"].compactMap { UTType($0) }
        let p = UIDocumentPickerViewController(forOpeningContentTypes: types.isEmpty ? [.data] : types, asCopy: true)
        p.allowsMultipleSelection = true
        p.delegate = self
        present(p, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        var got: [String] = []
        for u in urls { got += OrbitFonts.importFile(u) }
        rebuild()
        let a = UIAlertController(title: got.isEmpty ? "Couldn’t read that font" : "Font added",
                                  message: got.isEmpty ? "Choose a .ttf or .otf font file." : got.compactMap { UIFont(name: $0, size: 12)?.familyName }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ", "),
                                  preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default))
        present(a, animated: true)
    }
}

extension EditorViewController {
    /// opens the font list; `done` gets the chosen font's key
    func openFontPicker(current: String?, over: UIViewController? = nil, _ done: @escaping (String) -> Void) {
        let vc = FontPickerController(current: current, pick: done)
        let nav = UINavigationController(rootViewController: vc)
        nav.modalPresentationStyle = .formSheet
        nav.preferredContentSize = CGSize(width: 460, height: 640)
        nav.overrideUserInterfaceStyle = config.darkUI ? .dark : .light
        (over ?? self).present(nav, animated: true)
    }
}
