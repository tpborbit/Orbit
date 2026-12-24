import UIKit

/// Study with me, a focus room: your study video plays on the big screen (or floats, in a notebook) while the timer
/// runs. Which video, and how it follows the timer, is remembered on this iPad.
enum StudyRoom {
    private static let d = UserDefaults.standard
    /// the video's id in your library ("" = the first one there is)
    static var video: String {
        get { d.string(forKey: "orbit-study-video") ?? "" }
        set { d.set(newValue, forKey: "orbit-study-video") }
    }
    /// a playlist: its videos play one after another ("" = just your library)
    static var playlist: String {
        get { d.string(forKey: "orbit-study-playlist") ?? "" }
        set { d.set(newValue, forKey: "orbit-study-playlist") }
    }
    struct Choice { let key: String; let title: String; let words: String }
    static let choices: [Choice] = [
        Choice(key: "orbit-study-with", title: "Start with the session", words: "Start also plays the video"),
        Choice(key: "orbit-study-breaks", title: "Pause with the timer", words: "Also on a break, and it plays again after"),
        Choice(key: "orbit-study-stage", title: "Play on the big screen", words: "Off: the small player you can move"),
    ]
    static func on(_ key: String) -> Bool { d.object(forKey: key) as? Bool ?? true }
    static func set(_ key: String, _ v: Bool) { d.set(v, forKey: key) }
    static var starts: Bool { on("orbit-study-with") }
    static var pauses: Bool { on("orbit-study-breaks") }
    static var onStage: Bool { on("orbit-study-stage") }

    static var videos: [[String: Any]] { OrbitShell.state.videos }
    static var chosen: [String: Any]? {
        let all = videos
        if let v = all.first(where: { $0.str("id") == video }) { return v }
        return all.first { $0.bool("favorite") } ?? all.first
    }
    static var queue: [String] {
        guard let p = OrbitShell.state.playlists.first(where: { $0.str("id") == playlist }) else { return [] }
        return p.strs("videoIds")
    }

    /// this session was started in the study, so its video follows the timer
    static var follows = false
    private static var last = ""
    static func follow(_ s: ShellState) {
        let now = s.focusMode + "|" + s.focusStatus
        guard now != last else { return }
        last = now
        guard follows, pauses, OrbitStudy.window?.dock.hasVideo == true else { return }
        OrbitStudy.control(s.focusStatus == "running" && s.focusMode == "focus" ? "play" : "pause")
    }
}

/// what opens from the study's two buttons: the video, and its settings
final class StudyRoomController: UITableViewController {
    private let settings: Bool
    private let play: (String) -> Void
    private let changed: () -> Void
    private var videos: [[String: Any]] = []
    private var playlists: [[String: Any]] = []

    init(settings: Bool, changed: @escaping () -> Void, play: @escaping (String) -> Void) {
        self.settings = settings
        self.play = play
        self.changed = changed
        super.init(style: .insetGrouped)
        title = settings ? "Study with me" : "Your video"
        preferredContentSize = CGSize(width: 420, height: settings ? 330 : 520)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.accessibilityIdentifier = settings ? "study-room-settings" : "study-room-videos"
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        load()
    }

    private func load() {
        videos = StudyRoom.videos
        playlists = OrbitShell.state.playlists.filter { !$0.strs("videoIds").isEmpty }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { settings ? 1 : 3 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if settings { return StudyRoom.choices.count }
        return section == 0 ? 1 : section == 1 ? playlists.count : videos.count
    }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if settings { return nil }
        if section == 1 { return playlists.isEmpty ? nil : "Playlists" }
        return section == 2 && !videos.isEmpty ? "Videos" : nil
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        var c = cell.defaultContentConfiguration()
        c.secondaryTextProperties.color = .secondaryLabel
        if settings {
            let x = StudyRoom.choices[indexPath.row]
            c.text = x.title
            c.secondaryText = x.words
            let sw = UISwitch()
            sw.isOn = StudyRoom.on(x.key)
            sw.accessibilityLabel = x.title
            sw.addAction(UIAction { [weak self, weak sw] _ in
                StudyRoom.set(x.key, sw?.isOn ?? true)
                self?.changed()
            }, for: .valueChanged)
            cell.accessoryView = sw
            cell.selectionStyle = .none
        } else if indexPath.section == 0 {
            c.text = "Add a YouTube link…"
            c.image = UIImage(systemName: "plus.circle.fill")
        } else if indexPath.section == 1 {
            let p = playlists[indexPath.row]
            let n = p.strs("videoIds").count
            c.text = p.str("name")
            c.secondaryText = "\(n) video\(n == 1 ? "" : "s"), one after another"
            c.image = UIImage(systemName: "list.and.film")
            cell.accessoryType = StudyRoom.playlist == p.str("id") ? .checkmark : .none
        } else {
            let v = videos[indexPath.row]
            c.text = v.str("title").isEmpty ? "Video" : v.str("title")
            c.textProperties.numberOfLines = 2
            c.secondaryText = v.str("channel")
            if let i = FocusThumbs.kept(v.str("videoId")) {
                c.image = i
                c.imageProperties.maximumSize = CGSize(width: 84, height: 48)
                c.imageProperties.cornerRadius = 6
            } else { c.image = UIImage(systemName: "play.rectangle") }
            let mine = StudyRoom.playlist.isEmpty && StudyRoom.chosen?.str("id") == v.str("id")
            cell.accessoryType = mine ? .checkmark : .none
        }
        cell.contentConfiguration = c
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if settings { return }
        if indexPath.section == 0 { add(); return }
        var id = ""
        if indexPath.section == 1 {
            let p = playlists[indexPath.row]
            StudyRoom.playlist = p.str("id")
            id = p.strs("videoIds").first ?? ""
        } else {
            StudyRoom.playlist = ""
            id = videos[indexPath.row].str("id")
        }
        StudyRoom.video = id
        changed()
        play(id)
        dismiss(animated: true)
    }

    private func add() {
        let a = UIAlertController(title: "Add a video", message: "Paste a YouTube link. It goes into your Study With Me library.", preferredStyle: .alert)
        a.addTextField { f in
            f.placeholder = "YouTube link"
            f.keyboardType = .URL
            f.autocapitalizationType = .none
            f.autocorrectionType = .no
        }
        a.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        a.addAction(UIAlertAction(title: "Add", style: .default) { [weak self, weak a] _ in
            let link = (a?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !link.isEmpty else { return }
            let before = Set(StudyRoom.videos.map { $0.str("id") })
            OrbitShell.command("addVideo", ["url": link])
            self?.wait(before, tries: 16)
        })
        present(a, animated: true)
    }

    /// the new one is chosen as soon as it's in the library
    private func wait(_ before: Set<String>, tries: Int) {
        guard tries > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            if let v = StudyRoom.videos.first(where: { !before.contains($0.str("id")) }) {
                StudyRoom.video = v.str("id")
                StudyRoom.playlist = ""
                self?.load()
                self?.tableView.reloadData()
                self?.changed()
            } else { self?.wait(before, tries: tries - 1) }
        }
    }
}
