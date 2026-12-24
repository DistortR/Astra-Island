import Foundation

@main enum FeedTest {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID().uuidString
        let file = root.appendingPathComponent("rollout-\(id).jsonl")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let text = """
            {"timestamp":"\(stamp)","type":"session_meta","payload":{"id":"\(id)","cwd":"/tmp/demo"}}
            {"timestamp":"\(stamp)","type":"event_msg","payload":{"type":"task_started","turn_id":"turn"}}
            {"timestamp":"\(stamp)","type":"event_msg","payload":{"type":"item_completed","item":{"type":"AgentMessage","id":"msg","questions":[{"title":"Pick","options":["A","B"]}]}}}

            """
        try Data(text.utf8).write(to: file)
        let feed = Feed(root: root, socket: root.path + "/missing")
        let cards = feed.scan()
        assert(cards.count == 1 && cards[0].questions.count == 1)
        assert(!feed.canControl(cards[0]))
        try FileHandle(forWritingTo: file).truncate(atOffset: 0)
        do {
            try feed.send(.message("B"), card: cards[0], answer: true)
            fatalError("stale answer sent")
        } catch ControlError.changed {}
        assert(feed.scan().isEmpty)
        let choices = Menu.options.enumerated().map {
            ($0.offset == 1 ? "› " : "") + "\($0.offset+1). \($0.element)  details"
        }
        let screen = (["Plan", "Implement this plan?"] + choices + ["enter select · esc back"]).joined(
            separator: "\n")
        assert(Menu.parse(screen)?.selected == 1)
        assert(Menu.parse(screen + " now") == nil)
        assert(Menu.parse(screen.replacingOccurrences(of: "› ", with: "")) == nil)
        print("PASS • discovery, read-only fallback, stale answer rejected and tmux menu validation")
        if CommandLine.arguments.contains("--live") {
            let live = Feed()
            let rows = live.scan()
            print("Local cards", rows.count, "Desktop", rows.filter { $0.client == "Desktop" }.count)
        }
    }
}
