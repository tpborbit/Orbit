import UIKit

/// Study With Me: your library of study videos — Library (All, Favourites, Recently added), Groups,
/// Playlists, search, and videos grouped under headings. A video plays in the floating player (the same one
/// as before, so it follows your focus session and you can keep taking notes).
final class ShellStudy: ShellPage {
    private var list = "all"        // all | fav | recent | cat:<id> | pl:<id>
    private var query = ""
    /// Select: several videos at once (add to a playlist, group, favourite, remove, delete)
    private var selecting = false
    private var selected = Set<String>()
    override var maxWidth: CGFloat { 1300 }

    /// how the library is sorted; a playlist keeps its own order (arranged by you) unless sorted
    enum Sort: String, CaseIterable {
        case newest, oldest, name, nameDesc, channel
        var title: String {
            switch self {
            case .newest: return "Date added · newest first"
            case .oldest: return "Date added · oldest first"
            case .name: return "Name A–Z"
            case .nameDesc: return "Name Z–A"
            case .channel: return "Creator"
            }
        }
        func apply(_ v: [[String: Any]]) -> [[String: Any]] {
            switch self {
            case .newest: return v.sorted { $0.str("createdAt") > $1.str("createdAt") }
            case .oldest: return v.sorted { $0.str("createdAt") < $1.str("createdAt") }
            case .name: return v.sorted { $0.str("title").localizedCaseInsensitiveCompare($1.str("title")) == .orderedAscending }
            case .nameDesc: return v.sorted { $0.str("title").localizedCaseInsensitiveCompare($1.str("title")) == .orderedDescending }
            case .channel: return v.sorted { ($0.str("channel"), $0.str("title")) < ($1.str("channel"), $1.str("title")) }
            }
        }
    }
    private var sort: Sort {
        get { Sort(rawValue: UserDefaults.standard.string(forKey: "orbit-video-sort") ?? "") ?? .newest }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "orbit-video-sort") }
    }
    /// inside a playlist: its own order (nil) or a sort just for viewing
    private var playlistSort: Sort?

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

        let sortB = button(playlist != nil ? (playlistSort?.title ?? "Your order") : sort.title, symbol: "arrow.up.arrow.down") {}
        sortB.menu = sortMenu(playlist: playlist)
        sortB.showsMenuAsPrimaryAction = true
        sortB.accessibilityLabel = "Sort videos"
        var out: [UIView] = [header("Study With Me", "Plays with the official YouTube player", buttons: [
            sortB,
            button(selecting ? "Done" : "Select", symbol: selecting ? "checkmark" : "checkmark.circle") { [weak self] in
                guard let self = self else { return }
                self.selecting.toggle()
                self.selected = []
                self.pickingFor = nil
                self.refresh()
            },
            button("New playlist", symbol: "text.badge.plus") { [weak self] in
                self?.ask("New playlist", placeholder: "Playlist name", button: "Create") { v in OrbitShell.command("newPlaylist", ["name": v]) }
            },
            button("Add video", symbol: "plus", primary: true) { [weak self] in
                self?.addVideo()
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
            // a long name shortens; the number beside it always shows
            l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            parts += [l, spacer(), label("\(count)", t.font(12), t.text3)]
            let r = row(parts, spacing: 10)
            r.isLayoutMarginsRelativeArrangement = true
            r.layoutMargins = UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
            r.backgroundColor = on ? t.accentSoft : .clear
            r.layer.cornerRadius = 9
            let tap = ShellTap(r) { [weak self] in self?.show(key) }
            if on { tap.accessibilityTraits = [.button, .selected] }
            return tap
        }
        func head(_ s: String) -> UIView { label(s.uppercased(), t.font(11, .semibold), t.text3) }
        var side: [UIView] = [head("Library"), item("all", "All videos", vids.count, symbol: "play.rectangle"), item("fav", "Favourites", vids.filter { $0.bool("favorite") }.count, symbol: "heart"), item("recent", "Recently added", min(20, vids.count), symbol: "clock.arrow.circlepath"), head("Groups")]
        for c in st.categories { side.append(item("cat:\(c.str("id"))", c.str("name"), vids.filter { $0.str("categoryId") == c.str("id") }.count, dot: list == "cat:\(c.str("id"))" ? t.accent : t.separator)) }
        side.append(head("Playlists"))
        for p in st.playlists {
            let v = item("pl:\(p.str("id"))", p.str("name"), p.strs("videoIds").count, symbol: "music.note.list")
            let holder = ShellMenuView(menu: playlistMenu(p))
            v.translatesAutoresizingMaskIntoConstraints = false
            holder.addSubview(v)
            NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: holder.leadingAnchor), v.trailingAnchor.constraint(equalTo: holder.trailingAnchor), v.topAnchor.constraint(equalTo: holder.topAnchor), v.bottomAnchor.constraint(equalTo: holder.bottomAnchor)])
            side.append(holder)
        }
        if st.playlists.isEmpty { side.append(empty("None yet. New playlist, at the top, makes one.")) }
        let sideCol = column(side, spacing: 2)
        sideCol.setCustomSpacing(14, after: side[3])
        if let g = side.firstIndex(where: { ($0 as? UILabel)?.text == "PLAYLISTS" }), g > 0 { sideCol.setCustomSpacing(14, after: side[g - 1]) }
        let sideCard = card(nil, [sideCol], padding: 10)
        let wide = room >= 600
        if wide { sideCard.widthAnchor.constraint(equalToConstant: 240).isActive = true }

        // the videos on the right
        let search = ShellSearchField()
        search.style("Search title, creator or group", theme: t)
        search.text = query
        search.accessibilityIdentifier = "shell-study-search"
        search.addAction(UIAction { [weak self, weak search] _ in
            self?.query = search?.text ?? ""
            self?.refreshVideos()
        }, for: .editingChanged)
        searchField = search
        search.heightAnchor.constraint(equalToConstant: 40).isActive = true
        var right: [UIView] = wide ? [search] : [libraryChips(), search]
        let playing = st.video.str("id")
        if selecting { right.append(selectionBar(playlist: playlist)) }
        if let v = vids.first(where: { $0.str("id") == playing }) {
            let q = st.video.strs("queue")
            let pos = (q.firstIndex(of: playing) ?? 0) + 1
            right.append(card(nil, [row([label("▶︎", t.font(15), t.accentText), column([label("Playing: \(v.str("title"))", t.font(14, .semibold), t.text), label(q.count > 1 ? "\(pos) of \(q.count) in your queue · counts toward Focus" : "Counts toward Focus", t.font(12), t.text2)], spacing: 2), spacer(), button("Next", symbol: "forward.fill") { OrbitShell.command("nextVideo") }])], padding: 12))
        }
        videosBox = column([], spacing: 14)
        right.append(videosBox!)
        if playlist != nil { if let so = playlistSort { shown = so.apply(shown) } } else if q.isEmpty && list != "recent" { shown = sort.apply(shown) }
        currentShown = shown
        currentTitle = title
        let rightCol = column(right, spacing: 14)
        out.append(wide ? row([sideCard, rightCol], spacing: 18, align: .top) : rightCol)
        fillVideos()
        return out
    }

    /// a list on the left (or its chip at the top) was tapped
    private func show(_ key: String) {
        list = key
        query = ""
        playlistSort = nil
        refresh()
    }

    /// a narrow window: the library as chips across the top instead of the column on the left
    private func libraryChips() -> UIView {
        let on = query.trimmingCharacters(in: .whitespaces).isEmpty ? list : ""
        func item(_ key: String, _ name: String) -> UIButton { chip(name, on: on == key) { [weak self] in self?.show(key) } }
        var all: [UIButton] = [item("all", "All videos"), item("fav", "Favourites"), item("recent", "Recent")]
        for p in st.playlists {
            let b = item("pl:" + p.str("id"), p.str("name"))
            b.menu = playlistMenu(p)
            all.append(b)
        }
        for c in st.categories { all.append(item("cat:" + c.str("id"), c.str("name"))) }
        return chips(all)
    }

    /// hold a playlist: play, fill, arrange, delete
    private func playlistMenu(_ p: [String: Any]) -> UIMenu {
        UIMenu(children: [
            UIAction(title: "Play all", image: UIImage(systemName: "play.fill")) { _ in
                let ids = p.strs("videoIds")
                if let f = ids.first { OrbitShell.command("playVideo", ["id": f, "queue": ids]) }
            },
            UIAction(title: "Add videos from your library…", image: UIImage(systemName: "plus.rectangle.on.rectangle")) { [weak self] _ in
                // pick from All videos; the bar's "Add to “…”" puts them in
                self?.list = "all"; self?.query = ""
                self?.selecting = true; self?.selected = []
                self?.pickingFor = p.str("id")
                self?.refresh()
            },
            UIMenu(title: "Arrange by", image: UIImage(systemName: "arrow.up.arrow.down"), children: Sort.allCases.map { so in
                UIAction(title: so.title) { _ in OrbitShell.command("playlistSort", ["id": p.str("id"), "by": so.rawValue]) }
            }),
            UIAction(title: "Delete playlist", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in OrbitShell.command("deletePlaylist", ["id": p.str("id")]) },
        ])
    }

    private func addVideo() {
        ask("Add a video", placeholder: "YouTube link", button: "Add") { [weak self] v in
            var d: [String: Any] = ["url": v]
            if let l = self?.list, l.hasPrefix("cat:") { d["categoryId"] = String(l.dropFirst(4)) }
            // added while a playlist is open: straight into that playlist
            if let l = self?.list, l.hasPrefix("pl:") { d["playlistId"] = String(l.dropFirst(3)) }
            OrbitShell.command("addVideo", d)
        }
    }

    /// "Add videos from your library…": the playlist the selection goes into
    private var pickingFor: String?

    private func sortMenu(playlist: [String: Any]?) -> UIMenu {
        if playlist != nil {
            return UIMenu(title: "Show this playlist", children: [UIAction(title: "Your order", state: playlistSort == nil ? .on : .off) { [weak self] _ in self?.playlistSort = nil; self?.refresh() }]
                + Sort.allCases.map { so in UIAction(title: so.title, state: playlistSort == so ? .on : .off) { [weak self] _ in self?.playlistSort = so; self?.refresh() } })
        }
        return UIMenu(title: "Sort videos", children: Sort.allCases.map { so in
            UIAction(title: so.title, state: sort == so ? .on : .off) { [weak self] _ in self?.sort = so; self?.refresh() }
        })
    }

    /// the bar while selecting: count, Select all, Add to playlist, Group, Favourite, Remove, Delete
    private func selectionBar(playlist: [String: Any]?) -> UIView {
        let ids = Array(selected)
        let n = ids.count
        let countL = label(n == 0 ? "Tap videos to select them" : "\(n) selected", t.font(14, .semibold), t.text)
        let all = button(selected.count == currentShown.count && n > 0 ? "Select none" : "Select all", symbol: "checklist") { [weak self] in
            guard let self = self else { return }
            let every = Set(self.currentShown.map { $0.str("id") })
            self.selected = self.selected == every ? [] : every
            self.refresh()
        }
        var parts: [UIView] = [all]
        if let target = pickingFor, let pl = st.playlists.first(where: { $0.str("id") == target }) {
            let add = button("Add to “\(pl.str("name"))”", symbol: "text.badge.plus", primary: true) { [weak self] in
                guard let self = self, n > 0 else { return }
                OrbitShell.command("videosBulk", ["ids": ids, "action": "playlistAdd", "playlistId": target])
                self.selecting = false; self.selected = []; self.pickingFor = nil
                self.list = "pl:\(target)"
                self.refresh()
            }
            parts.append(add)
        } else {
            let addB = button("Add to playlist", symbol: "text.badge.plus") {}
            addB.menu = UIMenu(children: st.playlists.map { p in
                UIAction(title: p.str("name")) { [weak self] _ in
                    guard n > 0 else { return }
                    OrbitShell.command("videosBulk", ["ids": ids, "action": "playlistAdd", "playlistId": p.str("id")])
                    self?.selected = []; self?.refresh()
                }
            } + [UIAction(title: "New playlist…", image: UIImage(systemName: "plus")) { [weak self] _ in
                guard n > 0 else { return }
                self?.ask("New playlist", placeholder: "Playlist name", button: "Create") { name in
                    OrbitShell.command("videosBulk", ["ids": ids, "action": "newPlaylist", "name": name])
                    self?.selected = []; self?.refresh()
                }
            }])
            addB.showsMenuAsPrimaryAction = true
            let groupB = button("Group", symbol: "folder") {}
            groupB.menu = UIMenu(children: [UIAction(title: "No group") { [weak self] _ in
                OrbitShell.command("videosBulk", ["ids": ids, "action": "category", "categoryId": ""]); self?.selected = []; self?.refresh()
            }] + st.categories.map { c in
                UIAction(title: c.str("name")) { [weak self] _ in
                    OrbitShell.command("videosBulk", ["ids": ids, "action": "category", "categoryId": c.str("id")]); self?.selected = []; self?.refresh()
                }
            })
            groupB.showsMenuAsPrimaryAction = true
            let favB = button("Favourite", symbol: "heart") { [weak self] in
                guard n > 0 else { return }
                OrbitShell.command("videosBulk", ["ids": ids, "action": "favorite", "on": true]); self?.selected = []; self?.refresh()
            }
            parts += [addB, groupB, favB]
            if let pl = playlist {
                parts.append(button("Remove from playlist", symbol: "minus.circle") { [weak self] in
                    guard n > 0 else { return }
                    OrbitShell.command("videosBulk", ["ids": ids, "action": "playlistRemove", "playlistId": pl.str("id")]); self?.selected = []; self?.refresh()
                })
            }
            parts.append(button("Delete", symbol: "trash") { [weak self] in
                guard n > 0 else { return }
                let a = UIAlertController(title: "Delete \(n) video\(n == 1 ? "" : "s")?", message: "They’re removed from your library and every playlist.", preferredStyle: .alert)
                a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                a.addAction(UIAlertAction(title: "Delete", style: .destructive) { _ in
                    OrbitShell.command("videosBulk", ["ids": ids, "action": "delete"]); self?.selected = []; self?.refresh()
                })
                OrbitShell.root?.present(a)
            })
        }
        return card(nil, [countL, strip(parts)], padding: 12)
    }

    private weak var searchField: ShellSearchField?
    private var videosBox: UIStackView?
    private var currentShown: [[String: Any]] = []
    private var currentTitle = ""

    /// search: only the videos change (the field keeps the keyboard)
    private func refreshVideos() {
        let vids = st.videos
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty {
            refresh()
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
        if shown.isEmpty { box.addArrangedSubview(query.isEmpty ? nothingHere() : empty("No videos match. Try part of the title, the creator or a group.")) }
        for (name, vs) in groups where !vs.isEmpty {
            let ids = vs.map { $0.str("id") }
            box.addArrangedSubview(row([label(name, t.font(16, .bold), t.text), label("\(vs.count) video\(vs.count == 1 ? "" : "s")", t.font(12), t.text2), spacer(), button("Play all", symbol: "play.fill") {
                if let f = ids.first { OrbitShell.command("playVideo", ["id": f, "queue": ids]) }
            }]))
            let cells: [UIView] = vs.map { videoCard($0, queue: ids) }
            let width: CGFloat = room >= 600 ? room - 258 : room
            box.addArrangedSubview(tiles(cells, across: max(1, min(3, Int(width / 190)))))
        }
    }

    private func nothingHere() -> UIView {
        if list == "fav" { return emptyState("heart", "No favourites yet", "Tap the heart under a video to keep it here.") }
        return emptyState("play.rectangle", "No videos here yet", "Add a study-with-me or lo-fi video with its YouTube link.", action: ("Add video", "plus", { [weak self] in self?.addVideo() }))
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
        let heart = iconButton(fav ? "heart.fill" : "heart", fav ? "Remove from favourites" : "Add to favourites", tint: fav ? t.accent : t.text2)
        heart.addAction(UIAction { [weak heart] _ in
            if let h = heart, !fav { OrbitMotion.pop(h, from: 0.6) }
            OrbitShell.command("favoriteVideo", ["id": v.str("id"), "on": !fav])
        }, for: .touchUpInside)
        let more = iconButton("ellipsis", "Add to playlist or more", tint: t.text2)
        more.showsMenuAsPrimaryAction = true
        more.menu = videoMenu(v)
        let titleL = label(v.str("title"), t.font(14, .semibold), t.text, lines: 2)
        let by = label(v.str("channel") + (v.bool("sample") ? " · Sample" : ""), t.font(12), t.text2)
        let texts = column([titleL, by], spacing: 2)
        let bottom = row([texts, heart, more], spacing: 0, align: .top)
        let col = column([img, bottom], spacing: 8)
        img.isUserInteractionEnabled = true
        let vid = v.str("id")
        let picked = selected.contains(vid)
        let play = ShellTap(UIView()) { [weak self] in
            guard let self = self else { return }
            if self.selecting {
                if self.selected.contains(vid) { self.selected.remove(vid) } else { self.selected.insert(vid) }
                self.refresh()
            } else {
                OrbitShell.command("playVideo", ["id": vid, "queue": queue])
            }
        }
        play.accessibilityLabel = selecting ? (picked ? "Deselect \(v.str("title"))" : "Select \(v.str("title"))") : "Play \(v.str("title"))"
        if selecting {
            img.layer.borderWidth = picked ? 3 : 0
            img.layer.borderColor = t.accent.cgColor
            img.alpha = picked ? 1 : 0.85
            let tick = UIImageView(image: UIImage(systemName: picked ? "checkmark.circle.fill" : "circle"))
            tick.tintColor = picked ? t.accent : .white
            tick.backgroundColor = picked ? .white : UIColor.black.withAlphaComponent(0.25)
            tick.layer.cornerRadius = 13
            tick.translatesAutoresizingMaskIntoConstraints = false
            img.addSubview(tick)
            NSLayoutConstraint.activate([tick.widthAnchor.constraint(equalToConstant: 26), tick.heightAnchor.constraint(equalToConstant: 26), tick.topAnchor.constraint(equalTo: img.topAnchor, constant: 8), tick.trailingAnchor.constraint(equalTo: img.trailingAnchor, constant: -8)])
        }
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
        if list.hasPrefix("pl:"), let pl = st.playlists.first(where: { "pl:" + $0.str("id") == list }) {
            let order = pl.strs("videoIds")
            let at = order.firstIndex(of: id) ?? 0
            func move(_ to: Int) { OrbitShell.command("playlistMove", ["id": pl.str("id"), "videoId": id, "to": max(0, min(order.count - 1, to))]) }
            items.append(UIMenu(title: "Arrange", image: UIImage(systemName: "arrow.up.arrow.down"), children: [
                UIAction(title: "Move to top", image: UIImage(systemName: "arrow.up.to.line"), attributes: at == 0 ? .disabled : []) { _ in move(0) },
                UIAction(title: "Move up", image: UIImage(systemName: "arrow.up"), attributes: at == 0 ? .disabled : []) { _ in move(at - 1) },
                UIAction(title: "Move down", image: UIImage(systemName: "arrow.down"), attributes: at >= order.count - 1 ? .disabled : []) { _ in move(at + 1) },
                UIAction(title: "Move to bottom", image: UIImage(systemName: "arrow.down.to.line"), attributes: at >= order.count - 1 ? .disabled : []) { _ in move(order.count - 1) },
            ]))
            items.append(UIAction(title: "Remove from this playlist", image: UIImage(systemName: "minus.circle")) { _ in OrbitShell.command("removeFromPlaylist", ["playlistId": pl.str("id"), "videoId": id]) })
        }
        items.append(UIAction(title: "Delete video", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in OrbitShell.command("deleteVideo", ["id": id]) })
        return UIMenu(children: items)
    }
}
