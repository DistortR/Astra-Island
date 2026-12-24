import CryptoKit
import Foundation

typealias JSON = [String: Any]
enum ControlError: Error { case offline, declined, changed, uncertain }

// Codex serves WebSocket frames over a local Unix socket, not a TCP listener.
final class CodexSocket {
    private let stream: FileHandle
    private var sequence = 0
    private let deadline = DispatchTime.now() + 4
    init(path: String) throws {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ControlError.offline }
        stream = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var one: Int32 = 1
        var timeout = timeval(tv_sec: 4, tv_usec: 0)
        guard setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4) == 0,
            setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout))) == 0
        else { throw ControlError.offline }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { throw ControlError.offline }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else { throw ControlError.offline }
        try upgrade()
        _ = try call(
            "initialize",
            [
                "clientInfo": ["name": "astra_island", "version": "1.0"],
                "capabilities": ["experimentalApi": true],
            ])
        try write(Data(#"{"method":"initialized"}"#.utf8))
    }

    deinit { try? write(Data(), opcode: 8) }

    private func upgrade() throws {
        let key = withUnsafeBytes(of: UUID().uuid) { Data($0).base64EncodedString() }
        let request = [
            "GET / HTTP/1.1", "Host: localhost", "Connection: Upgrade", "Upgrade: websocket",
            "Sec-WebSocket-Version: 13", "Sec-WebSocket-Key: " + key, "", "",
        ].joined(separator: "\r\n")
        try stream.write(contentsOf: Data(request.utf8))
        var header = Data()
        while header.count < 8192 && !header.suffix(4).elementsEqual([13, 10, 13, 10]) {
            header += try read(1)
        }
        let challenge = Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8)
        let accept = Data(Insecure.SHA1.hash(data: challenge)).base64EncodedString()
        let lines = String(decoding: header, as: UTF8.self).components(separatedBy: "\r\n")
        guard lines.first?.hasPrefix("HTTP/1.1 101 ") == true,
            lines.contains(where: { $0.lowercased().hasPrefix("sec-websocket-accept: ") && $0.hasSuffix(accept) })
        else { throw ControlError.offline }
    }

    private func read(_ count: Int) throws -> Data {
        var data = Data()
        var descriptor = pollfd(fd: stream.fileDescriptor, events: Int16(POLLIN), revents: 0)
        while data.count < count {
            let now = DispatchTime.now()
            guard now < deadline else { throw ControlError.offline }
            let ms = Int32((deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000)
            guard poll(&descriptor, 1, ms) > 0, let chunk = try stream.read(upToCount: count - data.count),
                !chunk.isEmpty
            else { throw ControlError.offline }
            data += chunk
        }
        return data
    }
    private func write(_ payload: Data, opcode: UInt8 = 1) throws {
        var frame = Data([128 | opcode])
        if payload.count < 126 {
            frame.append(128 | UInt8(payload.count))
        } else {
            let size = payload.count <= 65535 ? 2 : 8
            frame.append(size == 2 ? 254 : 255)
            withUnsafeBytes(of: UInt64(payload.count).bigEndian) { frame.append(contentsOf: $0.suffix(size)) }
        }
        let mask = (0..<4).map { _ in UInt8.random(in: 0...255) }
        frame += mask
        for (i, byte) in payload.enumerated() { frame.append(byte ^ mask[i % 4]) }
        try stream.write(contentsOf: frame)
    }
    private func message() throws -> JSON {
        var data = Data()
        while true {
            let h = try read(2)
            let opcode = h[0] & 15
            guard h[0] & 112 == 0, h[1] < 128 else { throw ControlError.offline }
            var length = UInt64(h[1])
            if length >= 126 {
                length = try read(length == 126 ? 2 : 8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
            }
            guard length <= 16_777_216 - UInt64(data.count) else { throw ControlError.offline }
            let chunk = try read(Int(length))
            if opcode == 9 {
                try write(chunk, opcode: 10)
                continue
            }
            if opcode == 10 { continue }
            guard opcode == 1 || opcode == 0 else { throw ControlError.offline }
            data += chunk
            if h[0] & 128 != 0 { break }
        }
        guard let object = try JSONSerialization.jsonObject(with: data) as? JSON else {
            throw ControlError.offline
        }
        return object
    }
    func call(_ method: String, _ params: JSON) throws -> JSON {
        sequence += 1
        try write(JSONSerialization.data(withJSONObject: ["id": sequence, "method": method, "params": params]))
        while true {
            let reply = try message()
            guard reply["id"] as? Int == sequence, reply["method"] == nil else { continue }
            guard let result = reply["result"] as? JSON else { throw ControlError.declined }
            return result
        }
    }
}

struct Target: Equatable {
    let thread: String
    let turn: String
}
enum Action {
    case message(String)
    case stop
}

extension CodexSocket {
    func verify(_ target: Target) throws {
        let info = try call("thread/read", ["threadId": target.thread])
        guard let thread = info["thread"] as? JSON, let status = thread["status"] as? JSON,
            status["type"] as? String == "active"
        else { throw ControlError.changed }
        let result = try call(
            "thread/turns/list",
            [
                "threadId": target.thread, "limit": 1,
                "sortDirection": "desc", "itemsView": "notLoaded",
            ])
        guard let current = (result["data"] as? [JSON])?.first, current["id"] as? String == target.turn,
            current["status"] as? String == "inProgress"
        else { throw ControlError.changed }
    }

    func perform(_ action: Action, on target: Target) throws {
        try verify(target)
        do {
            switch action {
            case .stop:
                _ = try call("turn/interrupt", ["threadId": target.thread, "turnId": target.turn])
            case .message(let text):
                guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    text.count <= 8000
                else { throw ControlError.declined }
                let response = try call(
                    "turn/steer",
                    [
                        "threadId": target.thread, "expectedTurnId": target.turn,
                        "input": [["type": "text", "text": text, "text_elements": []] as JSON],
                    ])
                guard response["turnId"] as? String == target.turn else { throw ControlError.uncertain }
            }
        } catch ControlError.declined { throw ControlError.declined } catch { throw ControlError.uncertain }
    }
}
