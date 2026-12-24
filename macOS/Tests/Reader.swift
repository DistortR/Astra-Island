import Foundation

@main enum ReaderTest {
    static func main() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rollout-\(UUID()).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let now = Date()
        let time = ISO8601DateFormatter().string(from: now)
        let thread = UUID().uuidString
        func row(_ type: String, _ payload: JSON) throws -> Data {
            try JSONSerialization.data(withJSONObject: ["timestamp": time, "type": type, "payload": payload])
                + Data([10])
        }
        let start = try row("event_msg", ["type": "task_started", "turn_id": "t"])
        let step = try row(
            "event_msg",
            ["type": "agent_message", "phase": "commentary", "message": "2/5 · Build — token=not_public"])
        var data =
            try row("session_meta", ["id": thread, "cwd": "/tmp/Astra", "originator": "Codex Desktop"]) + start
            + step.dropLast()
        try data.write(to: url)
        var log = SessionLog()
        try log.read(url)
        assert(log.card?.total == 0)
        data.append(10)
        let op = try row(
            "event_msg", ["type": "item_completed", "item": ["id": "cmd", "type": "CommandExecution"]])
        data += op + op
        try data.write(to: url)
        try log.read(url)
        let active = log.card!
        assert(active.count == 2 && active.total == 5 && active.operations == 1)
        assert(active.project == "Astra" && !active.note.contains("not_public"))
        assert(!active.visible(now.addingTimeInterval(301)))
        data += try row(
            "event_msg",
            [
                "type": "item_completed",
                "item": [
                    "type": "AgentMessage", "id": "msg",
                    "questions": [["title": "Select", "options": ["A", "B"]]],
                ],
            ])
        try data.write(to: url)
        try log.read(url)
        let q = log.card!.questions.first!
        assert(q.options == ["A", "B"] && log.card!.visible(now.addingTimeInterval(301)))
        let text = try q.reply("B <3")
        assert(text.contains("request_user_input_async") && !text.contains("<3"))
        data += try row("response_item", ["type": "message", "role": "user", "content": [["text": text]]])
        data += try row("event_msg", ["type": "turn_aborted", "turn_id": "other"])
        try data.write(to: url)
        try log.read(url)
        assert(log.card!.questions.isEmpty && log.card!.end == nil)
        data += try row("event_msg", ["type": "task_complete", "turn_id": "t", "last_agent_message": "Ready"])
        try data.write(to: url)
        try log.read(url)
        assert(log.card!.note == "Ready" && !log.card!.visible(now.addingTimeInterval(16)))
        let prompt = ":::question_for_user{}\n\n### Which?\n\n1. **One**\n2. **Two**\n\n:::"
        assert(Question.parse(prompt, id: "m").first?.options == ["One", "Two"])
        print("PASS • partial lines, progress, duplicates, privacy, questions, stale turns and expiry")
    }
}
