import Foundation

// Wire protocol — see PROTOCOL.md for the human-readable spec.
// Every Event carries a `source` so the island is vendor-neutral
// (claude-code, codex, user scripts, etc. all share the same socket).

enum StatusState: String, Codable {
    case idle
    case working
    case error
}

struct PromptOption: Codable, Hashable {
    let id: String
    let label: String
}

enum Event {
    case status(source: String, state: StatusState, message: String?)
    case notification(source: String, title: String, body: String?, ttlMs: Int?)
    case prompt(source: String, id: String, title: String, options: [PromptOption])
    case dismiss(source: String?, id: String?)

    var source: String? {
        switch self {
        case .status(let s, _, _),
             .notification(let s, _, _, _),
             .prompt(let s, _, _, _):
            return s
        case .dismiss(let s, _):
            return s
        }
    }
}

extension Event: Codable {
    private enum CodingKeys: String, CodingKey {
        case type, source, state, message, title, body, ttlMs, id, options
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "status":
            self = .status(
                source: try c.decode(String.self, forKey: .source),
                state: try c.decode(StatusState.self, forKey: .state),
                message: try c.decodeIfPresent(String.self, forKey: .message)
            )
        case "notification":
            self = .notification(
                source: try c.decode(String.self, forKey: .source),
                title: try c.decode(String.self, forKey: .title),
                body: try c.decodeIfPresent(String.self, forKey: .body),
                ttlMs: try c.decodeIfPresent(Int.self, forKey: .ttlMs)
            )
        case "prompt":
            self = .prompt(
                source: try c.decode(String.self, forKey: .source),
                id: try c.decode(String.self, forKey: .id),
                title: try c.decode(String.self, forKey: .title),
                options: try c.decode([PromptOption].self, forKey: .options)
            )
        case "dismiss":
            self = .dismiss(
                source: try c.decodeIfPresent(String.self, forKey: .source),
                id: try c.decodeIfPresent(String.self, forKey: .id)
            )
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: c,
                debugDescription: "unknown event type: \(type)"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .status(let source, let state, let message):
            try c.encode("status", forKey: .type)
            try c.encode(source, forKey: .source)
            try c.encode(state, forKey: .state)
            try c.encodeIfPresent(message, forKey: .message)
        case .notification(let source, let title, let body, let ttlMs):
            try c.encode("notification", forKey: .type)
            try c.encode(source, forKey: .source)
            try c.encode(title, forKey: .title)
            try c.encodeIfPresent(body, forKey: .body)
            try c.encodeIfPresent(ttlMs, forKey: .ttlMs)
        case .prompt(let source, let id, let title, let options):
            try c.encode("prompt", forKey: .type)
            try c.encode(source, forKey: .source)
            try c.encode(id, forKey: .id)
            try c.encode(title, forKey: .title)
            try c.encode(options, forKey: .options)
        case .dismiss(let source, let id):
            try c.encode("dismiss", forKey: .type)
            try c.encodeIfPresent(source, forKey: .source)
            try c.encodeIfPresent(id, forKey: .id)
        }
    }
}

enum Response {
    case promptResponse(source: String, id: String, choice: String)
    case promptCancelled(source: String, id: String)
}

extension Response: Codable {
    private enum CodingKeys: String, CodingKey {
        case type, source, id, choice
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        let source = try c.decode(String.self, forKey: .source)
        let id = try c.decode(String.self, forKey: .id)
        switch type {
        case "promptResponse":
            self = .promptResponse(
                source: source, id: id,
                choice: try c.decode(String.self, forKey: .choice)
            )
        case "promptCancelled":
            self = .promptCancelled(source: source, id: id)
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type, in: c,
                debugDescription: "unknown response type: \(type)"
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .promptResponse(let source, let id, let choice):
            try c.encode("promptResponse", forKey: .type)
            try c.encode(source, forKey: .source)
            try c.encode(id, forKey: .id)
            try c.encode(choice, forKey: .choice)
        case .promptCancelled(let source, let id):
            try c.encode("promptCancelled", forKey: .type)
            try c.encode(source, forKey: .source)
            try c.encode(id, forKey: .id)
        }
    }
}

enum WireConstants {
    static let defaultSocketPath: String = {
        if let override = ProcessInfo.processInfo.environment["DYNAMIC_ISLAND_SOCK"],
           !override.isEmpty {
            return override
        }
        let home = NSHomeDirectory()
        return "\(home)/.dynamic-island/island.sock"
    }()

    static let lineDelimiter: UInt8 = 0x0A   // '\n'
    static let maxMessageBytes = 8 * 1024
}
