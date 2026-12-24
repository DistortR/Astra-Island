import Foundation

@main enum TransportTest {
    static func main() throws {
        let path = CommandLine.arguments[1]
        let owner = try CodexSocket(path: path)
        let reply = try owner.call("thread/loaded/list", [:])
        precondition(reply["data"] is [String])
        print("PASS • isolated Codex socket handshake and thread listing")
        func start() throws -> Target {
            let result = try owner.call(
                "thread/start",
                [
                    "cwd": ProcessInfo.processInfo.environment["CODEX_HOME"]!,
                    "modelProvider": "fixture", "model": "test", "approvalPolicy": "never", "sandbox": "read-only",
                ])
            let id = (result["thread"] as! JSON)["id"] as! String
            let turn = try owner.call(
                "turn/start", ["threadId": id, "input": [["type": "text", "text": "fixture"]]])
            return Target(thread: id, turn: (turn["turn"] as! JSON)["id"] as! String)
        }
        let a = try start()
        let b = try start()
        Thread.sleep(forTimeInterval: 0.15)
        let client = try CodexSocket(path: path)
        do {
            try client.perform(.stop, on: Target(thread: a.thread, turn: b.turn))
            fatalError("wrong turn accepted")
        } catch ControlError.changed {}
        let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CODEX_HOME"]!)
        let root = home.appendingPathComponent("replay")
        let link = home.appendingPathComponent("test-control.sock")
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let fixture = root.appendingPathComponent("rollout-test.jsonl")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let text = """
            {"timestamp":"\(stamp)","type":"session_meta","payload":{"id":"\(a.thread)","cwd":"/tmp/demo"}}
            {"timestamp":"\(stamp)","type":"event_msg","payload":{"type":"task_started","turn_id":"\(a.turn)"}}
            {"timestamp":"\(stamp)","type":"event_msg","payload":{"type":"item_completed","item":{"type":"AgentMessage","id":"msg","questions":[{"title":"Pick","options":["A","B"]}]}}}

            """
        try Data(text.utf8).write(to: fixture)
        let feed = Feed(root: root, socket: link.path)
        let card = feed.scan()[0]
        assert(!feed.canControl(card))
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: path)
        assert(feed.canControl(card))
        try fm.removeItem(at: link)
        assert(feed.scan().count == 1 && !feed.canControl(card))
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: path)
        assert(feed.canControl(card))
        try feed.send(.message("B"), card: card, answer: true)
        print("PASS • reconnected without losing progress, Codex accepted the fixture answer")
        try client.perform(.message("update A"), on: a)
        try client.perform(.stop, on: a)
        Thread.sleep(forTimeInterval: 0.3)
        let check = try CodexSocket(path: path)
        do {
            try check.verify(a)
            fatalError("interrupted chat still active")
        } catch ControlError.changed {}
        try check.verify(b)
        try check.perform(.stop, on: b)
        print("PASS • wrong turn blocked, steer accepted, stop isolated to A, B remained active")
    }
}
