import UIKit

/// Study With Me: your library of study videos — Library (All, Favourites, Recently added), Groups,
/// Playlists, search, and videos grouped under headings. A video plays in the floating player (the same one
/// as before, so it follows your focus session and you can keep taking notes).
final class ShellStudy: ShellPage {
    private var list = "all"        // all | fav | recent | cat:<id> | pl:<id>
    private var query = ""
    override var maxWidth: CGFloat { 1300 }

    override func build() -> [UIView] {
        let vids = st.videos
        var shown = vids
        var title = "All videos"
        if list == "fav" { shown = vids.filter { $0.bool("favorite") }; title = "Favourites" }
        if list == "recent" { shown = Array(vids.sorted { $0.str("createdAt") > $1.str("createdAt") }.prefix(20)); title = "Recently added" }
        if list.hasPrefix("cat:") {
            let id = String(list.dropFirst(4))
            shown = vids.filter { $0.str("categoryId") == id }
            title = st.categories.first { $0.str("id") == id }?.str("name") ?? "Group"
        }
        var playlist: [String: Any]?
        if list.hasPrefix("pl:") {
            let id = String(list.dropFirst(3))
            playlist = st.playlists.first { $0.str("id") == id }
            let order = playlist?.strs("videoIds") ?? []
            shown = order.compactMap { vid in vids.first { $0.str("id") == vid } }
            title = playlist?.str("name") ?? "Playlist"
        }
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            shown = vids.filter { v in
                v.str("title").lowercased().contains(q) || v.str("channel").lowercased().contains(q) || (st.categories.first { $0.str("id") == v.str("categoryId") }?.str("name").lowercased().contains(q) ?? false)
            }
            title = "Results"
        }

        var out: [UIView] = [header("Study With Me", "Plays with the official YouTube player", buttons: [
            button("New playlist", symbol: "text.badge.plus") { [weak self] in
                self?.ask("New playlist", placeholder: "Playlist name", button: "Create") { v in OrbitShell.command("newPlaylist", ["name": v]) }
            },
            button("Add video", symbol: "plus", primary: true) { [weak self] in
                self?.ask("Add a video", placeholder: "YouTube link", button: "Add") { v in
                    var d: [String: Any] = ["url": v]
                    if let l = self?.list, l.hasPrefix("cat:") { d["categoryId"] = String(l.dropFirst(4)) }
                    OrbitShell.command("addVideo", d)
                }
            },
        ])]

        // the library list on the left
        func item(_ key: String, _ name: String, _ count: Int, symbol: String? = nil, dot: UIColor? = nil) -> UIView {
            let on = list == key && q.isEmpty
            var parts: [UIView] = []
            if let s = symbol {
                let i = UIImageView(image: UIImage(systemName: s))
                i.tintColor = on ? t.accentText : t.text2
                parts.append(sized(i, w: 18, h: 18))
            } else if let d = dot {
                let v = sized(UIView(), w: 10, h: 10)
                v.backgroundColor = d
                v.layer.cornerRadius = 3
                parts.append(v)
            }
            let l = label(name, t.font(14, on ? .semibold : .regular), on ? t.accentText : t.text)
            parts += [l, spacer(), label("\(count)", t.font(12), t.text3)]
            let r = row(parts, spacing: 10)
            r.isLayoutMarginsRelativeArrangement = true
            r.layoutMargins = UIEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
            r.backgroundColor = on ? t.accentSoft : .clear
            r.layer.cornerRadius = 9
            return ShellTap(r) { [weak self] in self?.list = key; self?.query = ""; self?.apply(OrbitShell.state) }
        }
        func head(_ s: String) -> UIView { label(s.uppercased(), t.font(11, .semibold), t.text3) }
        var side: [UIView] = [head("Library"), item("all", "All videos", vids.count, symbol: "play.rectangle"), item("fav", "Favourites", vids.filter { $0.bool("favorite") }.count, symbol: "heart"), item("recent", "Recently added", min(20, vids.count), symbol: "clock.arrow.circlepath"), head("Groups")]
        for c in st.categories { side.append(item("cat:\(c.str("id"))", c.str("name"), vids.filter { $0.str("categoryId") == c.str("id") }.count, dot: list == "cat:\(c.str("id"))" ? t.accent : t.separator)) }
        side.append(head("Playlists"))
        for p in st.playlists {
            let v = item("pl:\(p.str("id"))", p.str("name"), p.strs("videoIds").count, symbol: "music.note.list")
            let holder = ShellMenuView(menu: UIMenu(children: [
                UIAction(title: "Play all", image: UIImage(systemName: "play.fill")) { _ in
                    let ids = p.strs("videoIds")
                    if let f = ids.first { OrbitShell.command("playVideo", ["id": f, "queue": ids]) }
                },
                UIAction(title: "Delete playlist", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in OrbitShell.command("deletePlaylist", ["id": p.str("id")]) },
            ]))
            v.translatesAutoresizingMaskIntoConstraints = false
            holder.addSubview(v)
            NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: holder.leadingAnchor), v.trailingAnchor.constraint(equalTo: holder.trailingAnchor), v.topAnchor.constraint(equalTo: holder.topAnchor), v.bottomAnchor.constraint(equalTo: holder.bottomAnchor)])
            side.append(holder)
        }
        if st.playlists.isEmpty { side.append(empty("No playlists yet.")) }
        let sideCol = column(side, spacing: 2)
        sideCol.setCustomSpacing(10, after: side[3])
        let sideCard = card(nil, [sideCol], padding: 10)
        sideCard.widthAnchor.constraint(equalToConstant: 240).isActive = true

        // the videos on the right
        let search = UISearchTextField()
        search.placeholder = "Search title, creator or group"
        search.text = query
        search.font = t.font(15)
        search.textColor = t.text
        search.backgroundColor = t.hover
        search.accessibilityIdentifier = "shell-study-search"
        search.addAction(UIAction { [weak self, weak search] _ in
            self?.query = search?.text ?? ""
            self?.refreshVideos()
        }, for: .editingChanged)
        searchField = search
        var right: [UIView] = [search]
        let playing = st.video.str("id")
        if let v = vids.first(where: { $0.str("id") == playing }) {
            let q = st.video.strs("queue")
            let pos = (q.firstIndex(of: playing) ?? 0) + 1
            right.append(card(nil, [row([label("▶︎", t.font(15), t.accentText), column([label("Playing: \(v.str("title"))", t.font(14, .semibold), t.text), label(q.count > 1 ? "\(pos) of \(q.count) in your queue · counts toward Focus" : "Counts toward Focus", t.font(12), t.text2)], spacing: 2), spacer(), button("Next", symbol: "forward.fill") { OrbitShell.command("nextVideo") }])], padding: 12))
        }
        videosBox = column([], spacing: 14)
        right.append(videosBox!)
        currentShown = shown
        currentTitle = title
        let rightCol = column(right, spacing: 14)
        out.append(row([sideCard, rightCol], spacing: 18, align: .top))
        fillVideos()
        return out
    }

    private weak var searchField: UISearchTextField?
    private var videosBox: UIStackView?
    private var currentShown: [[String: Any]] = []
    private var currentTitle = ""

    /// search: only the videos change (the field keeps the keyboard)
    private func refreshVideos() {
        let vids = st.videos
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty {
            apply(OrbitShell.state)
            searchField?.becomeFirstResponder()
            return
        }
        currentShown = vids.filter { v in
            v.str("title").lowercased().contains(q) || v.str("channel").lowercased().contains(q) || (st.categories.first { $0.str("id") == v.str("categoryId") }?.str("name").lowercased().contains(q) ?? false)
        }
        currentTitle = "Results"
        fillVideos()
        setNeedsLayout()
    }

    private func fillVideos() {
        guard let box = videosBox else { return }
        box.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let shown = currentShown
        // grouped by group when showing everything
        var groups: [(String, [[String: Any]])] = []
        if list == "all" && query.isEmpty {
            for c in st.categories {
                let vs = shown.filter { $0.str("categoryId") == c.str("id") }
                if !vs.isEmpty { groups.append((c.str("name"), vs)) }
            }
            let rest = shown.filter { v in !st.categories.contains { $0.str("id") == v.str("categoryId") } }
            if !rest.isEmpty { groups.append(("Other", rest)) }
        } else {
            groups = [(currentTitle, shown)]
        }
        if shown.isEmpty { box.addArrangedSubview(empty(query.isEmpty ? "No videos here yet. Add one with its YouTube link." : "No videos match.")) }
        for (name, vs) in groups {
            let ids = vs.map { $0.str("id") }
            box.addArrangedSubview(row([label(name, t.font(16, .bold), t.text), label("\(vs.count) video\(vs.count == 1 ? "" : "s")", t.font(12), t.text2), spacer(), button("Play all", symbol: "play.fill") {
                if let f = ids.first { OrbitShell.command("playVideo", ["id": f, "queue": ids]) }
            }]))
            var cells: [UIView] = vs.map { videoCard($0, queue: ids) }
            while cells.count % 3 != 0 { cells.append(UIView()) }
            for i in stride(from: 0, to: cells.count, by: 3) {
                box.addArrangedSubview(row(Array(cells[i..<i + 3]), spacing: 14, equal: true, align: .top))
            }
        }
    }

    private func videoCard(_ v: [String: Any], queue: [String]) -> UIView {
        let img = UIImageView()
        img.contentMode = .scaleAspectFill
        img.clipsToBounds = true
        img.layer.cornerRadius = 12
        img.backgroundColor = t.hover
        img.translatesAutoresizingMaskIntoConstraints = false
        img.heightAnchor.constraint(equalTo: img.widthAnchor, multiplier: 9.0 / 16.0).isActive = true
        ShellImages.load("https://i.ytimg.com/vi/\(v.str("videoId"))/mqdefault.jpg", into: img)
        let fav = v.bool("favorite")
        let heart = UIButton(type: .system)
        heart.setImage(UIImage(systemName: fav ? "heart.fill" : "heart"), for: .normal)
        heart.tintColor = fav ? t.accent : t.text2
        heart.accessibilityLabel = fav ? "Remove from favourites" : "Add to favourites"
        heart.addAction(UIAction { _ in OrbitShell.command("favoriteVideo", ["id": v.str("id"), "on": !fav]) }, for: .touchUpInside)
        let more = UIButton(type: .system)
        more.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        more.tintColor = t.text2
        more.showsMenuAsPrimaryAction = true
        more.accessibilityLabel = "Add to playlist or more"
        more.menu = videoMenu(v)
        let titleL = label(v.str("title"), t.font(14, .semibold), t.text, lines: 2)
        let by = label(v.str("channel") + (v.bool("sample") ? " · Sample" : ""), t.font(12), t.text2)
        let texts = column([titleL, by], spacing: 2)
        let bottom = row([texts, heart, more], spacing: 4, align: .top)
        let col = column([img, bottom], spacing: 8)
        img.isUserInteractionEnabled = true
        let play = ShellTap(UIView()) { OrbitShell.command("playVideo", ["id": v.str("id"), "queue": queue]) }
        play.accessibilityLabel = "Play \(v.str("title"))"
        play.translatesAutoresizingMaskIntoConstraints = false
        img.addSubview(play)
        NSLayoutConstraint.activate([play.leadingAnchor.constraint(equalTo: img.leadingAnchor), play.trailingAnchor.constraint(equalTo: img.trailingAnchor), play.topAnchor.constraint(equalTo: img.topAnchor), play.bottomAnchor.constraint(equalTo: img.bottomAnchor)])
        col.accessibilityIdentifier = "shell-video"
        return col
    }

    private func videoMenu(_ v: [String: Any]) -> UIMenu {
        let id = v.str("id")
        var items: [UIMenuElement] = []
        let pls = st.playlists.map { p in
            UIAction(title: p.str("name"), state: p.strs("videoIds").contains(id) ? .on : .off) { _ in
                OrbitShell.command(p.strs("videoIds").contains(id) ? "removeFromPlaylist" : "addToPlaylist", ["playlistId": p.str("id"), "videoId": id])
            }
        }
        items.append(UIMenu(title: "Add to playlist", image: UIImage(systemName: "text.badge.plus"), children: pls + [UIAction(title: "New playlist…", image: UIImage(systemName: "plus")) { [weak self] _ in
            self?.ask("New playlist", placeholder: "Playlist name", button: "Create") { name in OrbitShell.command("newPlaylist", ["name": name, "videoIds": [id]]) }
        }]))
        items.append(UIMenu(title: "Group", image: UIImage(systemName: "folder"), children: [UIAction(title: "No group", state: v.str("categoryId").isEmpty ? .on : .off) { _ in OrbitShell.command("videoCategory", ["id": id, "categoryId": ""]) }] + st.categories.map { c in
            UIAction(title: c.str("name"), state: v.str("categoryId") == c.str("id") ? .on : .off) { _ in OrbitShell.command("videoCategory", ["id": id, "categoryId": c.str("id")]) }
        }))
        items.append(UIAction(title: "Delete video", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in OrbitShell.command("deleteVideo", ["id": id]) })
        return UIMenu(children: items)
    }
}
