import Foundation

// One owner on the activity queue. Actions reread the exact log before dispatch.
final class Feed {
    static let home =
        ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
    let root: URL
    let socket: String
    private var logs = [URL: SessionLog]()
    private var paths = [String: URL]()
    private var nextDiscovery = Date.distantPast
    private var lastMenuScan = Date.distantPast
    private var menus = [Card]()

    init(
        root: URL = home.appendingPathComponent("sessions"),
        socket: String = home.appendingPathComponent("app-server-control/app-server-control.sock").path
    ) {
        self.root = root
        self.socket = socket
    }
    func scan() -> [Card] {
        let now = Date()
        if now >= nextDiscovery {
            discover(now)
            nextDiscovery = now.addingTimeInterval(4)
        }
        paths.removeAll()
        var cards = [String: Card]()
        var agents = [String: Int]()
        for url in logs.keys {
            do { try logs[url]?.read(url) } catch {
                logs[url] = nil
                continue
            }
            guard let log = logs[url], let card = log.card, card.visible(now) else { continue }
            if log.hidden {
                if let parent = log.parent, card.end == nil { agents[parent, default: 0] += 1 }
                continue
            }
            guard cards[card.id]?.updated ?? .distantPast < card.updated else { continue }
            paths[card.id] = url
            cards[card.id] = card
        }
        for (id, n) in agents { cards[id]?.agents = n }
        if root == Self.home.appendingPathComponent("sessions"), now.timeIntervalSince(lastMenuScan) > 2 {
            menus = Menu.list().map { $0.card }
            lastMenuScan = now
        }
        return menus + cards.values.sorted { $0.updated > $1.updated }
    }

    private func discover(_ now: Date) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]
        guard
            let files = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: Array(keys),
                options: .skipsHiddenFiles)
        else {
            logs.removeAll()
            return
        }
        var recent = Set<URL>()
        for case let url as URL in files
        where url.pathExtension == "jsonl" && url.lastPathComponent.hasPrefix("rollout-") {
            guard let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true,
                v.isSymbolicLink != true, let date = v.contentModificationDate,
                now.timeIntervalSince(date) < 7205
            else { continue }
            recent.insert(url)
            if logs[url] == nil { logs[url] = SessionLog() }
        }
        logs = logs.filter { recent.contains($0.key) }
    }

    func canControl(_ card: Card) -> Bool {
        if card.menu != nil { return true }
        guard card.end == nil, FileManager.default.fileExists(atPath: socket) else { return false }
        do {
            try CodexSocket(path: socket).verify(card.target)
            return true
        } catch { return false }
    }

    func send(_ action: Action, card: Card, answer: Bool) throws {
        if let menu = card.menu, case .message(let text) = action, answer {
            try menu.choose(text)
            return
        }
        guard let url = paths[card.id] else { throw ControlError.changed }
        try logs[url]?.read(url)
        guard let fresh = logs[url]?.card, fresh.target == card.target, fresh.end == nil,
            fresh.visible(Date()), fresh.questions.first == card.questions.first
        else { throw ControlError.changed }
        var request = action
        if answer {
            guard let question = fresh.questions.first, case .message(let text) = action,
                !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { throw ControlError.changed }
            request = .message(try question.reply(text))
        }
        try CodexSocket(path: socket).perform(request, on: card.target)
    }
}
