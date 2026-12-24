import Foundation
import LichtstandKit

/// Zerlegt einen Strom (`text/event-stream`) in Ereignisse. Die Stücke dürfen überall enden, auch mitten in einem Umlaut.
struct EventReader {
    struct Event: Equatable { var name = "", data = "" }
    private var line: [UInt8] = [], event = Event(), hasData = false, endedWithReturn = false

    mutating func take(_ chunk: Data) -> [Event] {
        var found: [Event] = []
        for byte in chunk {
            defer { endedWithReturn = byte == 13 }
            switch byte {
            case 10 where endedWithReturn: break
            case 10, 13: if let event = endLine() { found.append(event) }
            default: line.append(byte)
            }
        }
        return found
    }

    /// Eine leere Zeile schließt ein Ereignis ab.
    private mutating func endLine() -> Event? {
        let text = String(decoding: line, as: UTF8.self)
        line = []
        guard !text.isEmpty else {
            defer { event = Event(); hasData = false }
            return hasData ? event : nil
        }
        let colon = text.firstIndex(of: ":") ?? text.endIndex
        var value = text[colon...].dropFirst()
        if value.first == " " { value = value.dropFirst() }
        switch text[..<colon] {
        case "event": event.name = String(value)
        case "data": event.data += (hasData ? "\n" : "") + value; hasData = true
        default: break      // Kommentar wie „: ping“
        }
        return nil
    }
}

/// Ein Aufruf einer Aktion durch das Modell.
struct ToolCall: Sendable, Equatable { let id: String, name: String, input: JSONValue }

/// Eine vollständige Antwort des Modells.
struct ServerAnswer: Sendable, Equatable {
    enum Stop: Sendable, Equatable { case finished, tools, cut, refused, schemaFailed }
    /// Blöcke genau so, wie sie im Verlauf zurückgehen.
    let content: [JSONValue]
    let stop: Stop, revision: String?, quota: Quota?
    var text: String { content.compactMap { $0["type"]?.text == "text" ? $0["text"]?.text : nil }.joined() }
    var calls: [ToolCall] {
        content.compactMap { block in
            guard block["type"]?.text == "tool_use", let id = block["id"]?.text, let name = block["name"]?.text else { return nil }
            return ToolCall(id: id, name: name, input: block["input"] ?? [:])
        }
    }
}

/// Setzt die Ereignisse einer Antwort wieder zusammen. Gültig ist sie erst mit dem Schlussereignis unseres Servers.
struct AnswerReader {
    enum Piece: Equatable { case thinking, text(block: Int, String), tool }

    private var events = EventReader()
    private var blocks: [Int: JSONValue] = [:], open: Set<Int> = [], inputs: [Int: String] = [:]
    private var reason: String?, isBroken = false
    private var last: JSONValue?

    mutating func take(_ chunk: Data) -> [Piece] { events.take(chunk).compactMap { read($0) } }

    private mutating func read(_ event: EventReader.Event) -> Piece? {
        guard last == nil, let data = try? JSONValue(data: Data(event.data.utf8)) else { return nil }
        if event.name == "lichtstand" { last = data; return nil }
        let index = data["index"]?.int ?? 0
        switch data["type"]?.text {
        case "content_block_start":
            guard let block = data["content_block"], block.fields != nil else { isBroken = true; return nil }
            blocks[index] = block; open.insert(index)
            switch block["type"]?.text {
            case "thinking", "redacted_thinking": return .thinking
            case "tool_use": return .tool
            case "text": return block["text"]?.text.flatMap { $0.isEmpty ? nil : .text(block: index, $0) }
            default: return nil
            }
        case "content_block_delta":
            guard let delta = data["delta"], blocks[index] != nil else { isBroken = true; return nil }
            switch delta["type"]?.text {
            case "text_delta":
                let text = delta["text"]?.text ?? ""
                add(text, to: "text", of: index)
                return text.isEmpty ? nil : .text(block: index, text)
            case "thinking_delta": add(delta["thinking"]?.text ?? "", to: "thinking", of: index)
            case "signature_delta": add(delta["signature"]?.text ?? "", to: "signature", of: index)
            case "input_json_delta": inputs[index, default: ""] += delta["partial_json"]?.text ?? ""
            default: break
            }
        case "content_block_stop":
            open.remove(index)
            // Ohne Eingabe bleibt das leere Objekt vom Anfang stehen.
            if let text = inputs[index], !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let input = try? JSONValue(data: Data(text.utf8)), input.fields != nil { set(input, at: "input", of: index) } else { isBroken = true }
            }
        case "message_delta": reason = data["delta"]?["stop_reason"]?.text ?? reason
        default: break
        }
        return nil
    }

    private mutating func set(_ value: JSONValue, at key: String, of index: Int) {
        var fields = blocks[index]?.fields ?? [:]
        fields[key] = value
        blocks[index] = .object(fields)
    }
    private mutating func add(_ text: String, to key: String, of index: Int) { set(.string((blocks[index]?[key]?.text ?? "") + text), at: key, of: index) }

    /// Nach dem Ende des Stroms.
    func finish() throws -> ServerAnswer {
        guard let last else { throw ServerProblem(.interrupted) }
        guard last["type"]?.text == "done" else { throw ServerProblem(last) }
        guard let reason else { throw ServerProblem(.interrupted) }
        var stop: ServerAnswer.Stop = switch reason {
        case "tool_use": .tools
        case "max_tokens", "model_context_window_exceeded": .cut
        case "refusal": .refused
        case "schema_enforcement_failed": .schemaFailed
        default: .finished
        }
        // Eine Eingabe, die kein JSON ist, ist so unbrauchbar wie eine, die nicht zum Schema passt.
        if isBroken || !open.isEmpty, stop == .tools || stop == .finished { stop = .schemaFailed }
        let answer = ServerAnswer(content: blocks.sorted { $0.key < $1.key }.map(\.value), stop: stop, revision: last["revision"]?.text, quota: Quota(last["quota"]))
        // Ein Aufruf ohne das Zeichen zum Ausführen gehört nicht in den Verlauf.
        guard stop == .finished, !answer.calls.isEmpty else { return answer }
        return ServerAnswer(content: answer.content, stop: .schemaFailed, revision: answer.revision, quota: answer.quota)
    }
}
