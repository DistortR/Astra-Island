import CryptoKit
import Foundation

struct Menu: Equatable {
    static let options = ["Yes, implement this plan", "Yes, clear context and implement", "No, stay in Plan mode"]
    static let heading = "Implement this plan?"
    let pane: String, token: String
    var selected: Int

    var card: Card {
        var item = Card(
            target: Target(thread: "tmux " + pane, turn: token), project: "tmux " + pane,
            client: "CLI", start: Date(), updated: Date())
        item.questions = [Question(message: token, index: selected, title: Self.heading, options: Self.options)]
        item.note = "Review the plan in pane \(pane). Clearing context starts a new chat."
        item.menu = self
        return item
    }
    static func parse(_ text: String) -> (selected: Int, before: String)? {
        guard let range = text.range(of: heading, options: .backwards) else { return nil }
        let lines = text[range.upperBound...].split(separator: "\n").map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        guard lines.last == "enter select · esc back" else { return nil }
        let rows = lines.filter { $0.firstMatch(of: /^(?:› )?\d+\.\s/) != nil }
        guard rows.count == 3, rows.filter({ $0.hasPrefix("› ") }).count == 1,
            let current = rows.firstIndex(where: { $0.hasPrefix("› ") })
        else { return nil }
        for i in rows.indices {
            let line = rows[i].dropFirst(i == current ? 2 : 0)
            let prefix = "\(i+1). \(options[i])"
            guard line == prefix || line.hasPrefix(prefix + "  ") else { return nil }
        }
        return (current, String(text[..<range.lowerBound]))
    }

    private static func run(_ executable: String, _ arguments: [String]) -> String? {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: executable)
        task.arguments = arguments
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { if task.isRunning { task.terminate() } }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return task.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
    }
    private static func tmux(_ args: [String]) -> String? {
        guard
            let bin = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux"].first(
                where: FileManager.default.isExecutableFile(atPath:))
        else { return nil }
        return run(bin, ["-L", "default"] + args)
    }
    static func list() -> [Menu] {
        guard FileManager.default.fileExists(atPath: "/tmp/tmux-\(getuid())/default"),
            let panes = tmux([
                "list-panes", "-a", "-f", "#{C:Implement this plan?}", "-F",
                "#{pane_id} #{pane_tty} #{pane_current_command} #{pane_in_mode} #{synchronize-panes}",
            ])
        else { return [] }
        return panes.split(separator: "\n").compactMap { line -> Menu? in
            let fields = line.split(separator: " ").map(String.init)
            guard fields.count == 5, fields[0].wholeMatch(of: /%\d+/) != nil,
                fields[1].wholeMatch(of: /\/dev\/ttys\d+/) != nil, fields[2...] == ["codex", "0", "0"],
                let processes = run("/bin/ps", ["-t", String(fields[1].dropFirst(5)), "-o", "pid=,tpgid=,comm="])
            else { return nil }
            let leaders = processes.split(separator: "\n").filter {
                let f = $0.split(maxSplits: 2, whereSeparator: \.isWhitespace)
                return f.count == 3 && f[0] == f[1] && f[2].split(separator: "/").last == "codex"
            }
            guard leaders.count == 1, let leader = leaders.first,
                let text = tmux(["capture-pane", "-p", "-t", fields[0]]), let menu = parse(text)
            else { return nil }
            let signature = SHA256.hash(data: Data("\(line)\n\(leader)\n\(menu.before)".utf8))
            return Menu(pane: fields[0], token: Data(signature).base64EncodedString(), selected: menu.selected)
        }
    }
    func choose(_ text: String) throws {
        guard let target = Self.options.firstIndex(of: text), Self.list().contains(self) else {
            throw ControlError.changed
        }
        var expected = self
        if selected != target {
            let keys = Array(repeating: target > selected ? "Down" : "Up", count: abs(target - selected))
            guard Self.tmux(["send-keys", "-t", pane] + keys) != nil else { throw ControlError.uncertain }
            expected.selected = target
            for _ in 0..<8 {
                Thread.sleep(forTimeInterval: 0.05)
                if Self.list().contains(expected) { break }
            }
        }
        guard Self.list().contains(expected) else { throw ControlError.changed }
        guard Self.tmux(["send-keys", "-t", pane, "Enter"]) != nil else { throw ControlError.uncertain }
    }
}
