import Foundation

private func clean(_ value: String) -> String {
    let pattern =
        #"(?i)\x60[^\x60]*(?:\x60|$)|\b(?:bearer|password|passwd|secret|auth(?:orization)?|token|api[_-]?key)\s*[:= ]\s*\S+|(?:sk-|ghp_|github_pat_)\S+|[A-Za-z0-9_-]{36,}|https?://\S+|(?:~?/)[\w.-]+/\S*"#
    let text = value.replacingOccurrences(of: pattern, with: "…", options: .regularExpression)
    return String(
        text.replacingOccurrences(of: "**", with: "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .prefix(300))
}

struct Question: Equatable {
    let message: String
    let index: Int
    let title: String
    let options: [String]

    static func parse(_ text: String, id: String) -> [Question] {
        let blocks = text.components(separatedBy: ":::question_for_user").dropFirst()
        return blocks.enumerated().compactMap { i, block in
            guard let end = block.range(of: "\n:::") else { return nil }
            let lines = block[..<end.lowerBound].split(separator: "\n")
            guard let heading = lines.first(where: { $0.hasPrefix("### ") }) else { return nil }
            let choices = lines.compactMap { line -> String? in
                guard let m = line.firstMatch(of: /^\s*\d+\.\s+\*\*(.+?)\*\*/) else { return nil }
                return String(m.1)
            }
            return Question(message: id, index: i, title: String(heading.dropFirst(4)), options: choices)
        }
    }

    func reply(_ answer: String) throws -> String {
        func json(_ value: Any) throws -> String {
            String(
                decoding: try JSONSerialization.data(withJSONObject: value, options: .withoutEscapingSlashes),
                as: UTF8.self)
        }
        let key = try json(["request_user_input_async", message, index] as [Any])
        let body = try json([["answer": answer, "question": title, "questionItemId": key]])
        return "<send_user_message_question_reply>\n" + body.replacingOccurrences(of: "<", with: "\\u003c")
            + "\n</send_user_message_question_reply>"
    }
}

struct Card: Identifiable {
    let target: Target
    let project: String
    let client: String
    let start: Date
    var updated: Date
    var end: Date?
    var stopped = false
    var title = "Working", note = "", activity = ""
    var count = 0, total = 0, operations = 0, agents = 0
    var files = Set<String>()
    var recent = [Date]()
    var questions = [Question]()
    var menu: Menu?
    var id: String { target.thread }
    var heading: String {
        if !questions.isEmpty { return "Awaiting input" }
        if end != nil { return stopped ? "Interrupted" : "Reply ready" }
        return title == "Working" && !activity.isEmpty ? activity : title
    }
    func visible(_ now: Date) -> Bool {
        if !questions.isEmpty { return now.timeIntervalSince(updated) <= 7200 }
        if let end { return now.timeIntervalSince(end) <= 15 }
        return now.timeIntervalSince(updated) <= 300
    }
}

// Access each log on the feed queue only. Never advance past a partial record.
struct SessionLog {
    private static let seconds = ISO8601DateFormatter()
    private static let millis: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private var offset: UInt64 = 0
    private var identity: UInt64?
    private var thread = "", project = "", client = "Codex"
    private var seen = Set<String>()
    private(set) var hidden = false
    private(set) var parent: String?
    private(set) var card: Card?

    mutating func read(_ url: URL) throws {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular else { throw ControlError.changed }
        let inode = attrs[.systemFileNumber] as? UInt64
        let size = attrs[.size] as? UInt64 ?? 0
        if inode != identity || size < offset {
            self = SessionLog()
            identity = inode
        }
        guard size > offset else { return }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        try file.seek(toOffset: offset)
        var data = Data()
        while let chunk = try file.read(upToCount: 262144), !chunk.isEmpty {
            data += chunk
            while let newline = data.firstIndex(of: 10) {
                let raw = data[..<newline]
                offset += UInt64(raw.count + 1)
                if let row = try? JSONSerialization.jsonObject(with: raw) as? JSON,
                    let kind = row["type"] as? String,
                    ["session_meta", "event_msg", "response_item"].contains(kind),
                    let p = row["payload"] as? JSON, let stamp = row["timestamp"] as? String,
                    let date = Self.millis.date(from: stamp) ?? Self.seconds.date(from: stamp)
                {
                    event(kind, p, date)
                }
                data.removeSubrange(...newline)
            }
            if data.count > 32 * 1024 * 1024 { throw ControlError.changed }
        }
    }

    private mutating func event(_ kind: String, _ p: JSON, _ time: Date) {
        if kind == "session_meta" {
            guard let id = p["id"] as? String, UUID(uuidString: id) != nil else { return }
            thread = id
            project = clean(URL(fileURLWithPath: p["cwd"] as? String ?? "/").lastPathComponent)
            let source = p["source"] as? JSON
            hidden = source?["subagent"] != nil
            let spawn = (source?["subagent"] as? JSON)?["thread_spawn"] as? JSON
            parent = (p["parent_thread_id"] ?? spawn?["parent_thread_id"]) as? String
            let origin = p["originator"] as? String ?? ""
            client = origin.localizedCaseInsensitiveContains("desktop") ? "Desktop" : "CLI"
            return
        }
        guard !thread.isEmpty, let type = p["type"] as? String else { return }
        if kind == "event_msg", ["task_started", "turn_started"].contains(type),
            let turn = p["turn_id"] as? String
        {
            guard turn != card?.target.turn else { return }
            card = Card(
                target: Target(thread: thread, turn: turn), project: project, client: client, start: time,
                updated: time)
            seen.removeAll()
            return
        }
        guard var current = card, current.end == nil,
            (p["turn_id"] as? String ?? current.target.turn) == current.target.turn
        else { return }
        current.updated = time
        defer { card = current }
        if kind == "response_item" {
            current.response(p, type)
        } else if ["task_complete", "turn_completed", "turn_aborted", "task_failed"].contains(type) {
            current.end = time
            current.stopped = type == "turn_aborted" || type == "task_failed"
            if let text = p["last_agent_message"] as? String, current.questions.isEmpty {
                current.note = clean(text.components(separatedBy: "\n\n").first ?? "")
            }
            if current.stopped { current.questions.removeAll() }
        } else if type == "agent_message", p["phase"] as? String == "commentary" {
            current.comment(p["message"] as? String ?? "")
        } else if type == "item_completed", let item = p["item"] as? JSON {
            if let id = item["id"] as? String, !seen.insert(id).inserted { return }
            current.item(item, time)
        }
    }
}

extension Card {
    fileprivate mutating func response(_ p: JSON, _ type: String) {
        if type == "function_call", p["name"] as? String == "update_plan",
            let args = p["arguments"] as? String,
            let data = try? JSONSerialization.jsonObject(with: Data(args.utf8)) as? JSON,
            let plan = data["plan"] as? [JSON]
        {
            total = plan.count
            count = plan.filter { $0["status"] as? String == "completed" }.count
            if let step = plan.first(where: { $0["status"] as? String == "in_progress" })?["step"] as? String {
                title = clean(step)
            }
        }
        guard type == "message", p["role"] as? String == "user" else { return }
        for part in p["content"] as? [JSON] ?? [] {
            guard let text = part["text"] as? String, text.hasPrefix("<send_user_message_question_reply>"),
                let raw = text.split(separator: ">", maxSplits: 1).last?.components(separatedBy: "</").first,
                let answers = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [JSON]
            else { continue }
            for answer in answers {
                guard let key = answer["questionItemId"] as? String,
                    let ids = try? JSONSerialization.jsonObject(with: Data(key.utf8)) as? [Any],
                    ids.count == 3
                else { continue }
                questions.removeAll { $0.message == ids[1] as? String && $0.index == ids[2] as? Int }
            }
        }
    }

    fileprivate mutating func comment(_ text: String) {
        note = clean(text)
        if let m = text.firstMatch(of: /^(\d{1,4})\/(\d{1,4})\s*·\s*(.+)/),
            let done = Int(m.1), let all = Int(m.2), done <= all, all > 0
        {
            count = done
            total = all
            let parts = String(m.3).components(separatedBy: " — ")
            title = clean(parts[0])
            note = clean(parts.dropFirst().joined(separator: " — "))
        }
    }

    fileprivate mutating func item(_ item: JSON, _ date: Date) {
        guard let type = item["type"] as? String else { return }
        if type == "AgentMessage" {
            let text = (item["content"] as? [JSON] ?? []).compactMap { $0["text"] as? String }.joined(
                separator: " ")
            if item["phase"] as? String == "commentary" { comment(text) }
            guard let id = item["id"] as? String else { return }
            let structured = (item["questions"] as? [JSON] ?? []).enumerated().compactMap { i, q -> Question? in
                guard let title = q["title"] as? String else { return nil }
                return Question(message: id, index: i, title: title, options: q["options"] as? [String] ?? [])
            }
            questions += structured.isEmpty ? Question.parse(text, id: id) : structured
            return
        }
        let labels = [
            "CommandExecution": "Running commands", "FileChange": "Editing files",
            "McpToolCall": "Using a tool", "WebSearch": "Searching the web", "ImageView": "Reviewing an image",
            "Plan": "Planning", "SubAgentActivity": "Working with agents",
        ]
        guard let label = labels[type] else { return }
        activity = label
        operations += 1
        recent = recent.filter { date.timeIntervalSince($0) < 35 } + [date]
        if type == "FileChange", item["status"] as? String != "failed" {
            files.formUnion((item["changes"] as? [JSON] ?? []).compactMap { $0["path"] as? String })
        }
    }
}
