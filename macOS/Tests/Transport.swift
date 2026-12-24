import Foundation

@main enum TransportTest {
    static func main() throws {
        let path = CommandLine.arguments[1]
        let owner = try CodexSocket(path: path)
        let reply = try owner.call("thread/loaded/list", [:])
        precondition(reply["data"] is [String])
        print("PASS • isolated Codex socket handshake and thread listing")
        func start() throws -> Target {
            let result = try owner.call("thread/start", ["cwd": ProcessInfo.processInfo.environment["CODEX_HOME"]!,
                "modelProvider":"fixture", "model":"test", "approvalPolicy":"never", "sandbox":"read-only"])
            let id = (result["thread"] as! JSON)["id"] as! String
            let turn = try owner.call("turn/start", ["threadId":id, "input":[["type":"text","text":"fixture"]]])
            return Target(thread:id, turn:(turn["turn"] as! JSON)["id"] as! String)
        }
        let a = try start(), b = try start()
        Thread.sleep(forTimeInterval:0.15)
        let client = try CodexSocket(path:path)
        do {
            try client.perform(.stop, on:Target(thread:a.thread, turn:b.turn))
            fatalError("wrong turn accepted")
        } catch ControlError.changed {}
        try client.perform(.message("update A"), on:a)
        try client.perform(.stop, on:a)
        Thread.sleep(forTimeInterval:0.3)
        let check = try CodexSocket(path:path)
        do {
            try check.verify(a)
            fatalError("interrupted chat still active")
        } catch ControlError.changed {}
        try check.verify(b)
        try check.perform(.stop, on:b)
        print("PASS • wrong turn blocked, steer accepted, stop isolated to A, B remained active")
    }
}
