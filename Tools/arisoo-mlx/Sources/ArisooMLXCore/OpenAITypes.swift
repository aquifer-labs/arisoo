import Foundation

/// Response payload for `GET /health`.
public struct HealthResponse: Codable, Sendable {
  public let status: String
  public let loaded: Bool
  public let model: String
  public let freeRAMMB: Int
  public let rssMB: Int
  public let thermalState: String
  public let idleSecs: Double
  public let activeRequests: Int

  enum CodingKeys: String, CodingKey {
    case status
    case loaded
    case model
    case freeRAMMB = "free_ram_mb"
    case rssMB = "rss_mb"
    case thermalState = "thermal_state"
    case idleSecs = "idle_secs"
    case activeRequests = "active_requests"
  }
}

/// Response payload for `GET /v1/models`.
public struct ModelsListResponse: Codable, Sendable {
  public let object: String
  public let data: [ModelEntry]

  public struct ModelEntry: Codable, Sendable {
    public let id: String
    public let object: String
    public let created: Int
    public let ownedBy: String

    enum CodingKeys: String, CodingKey {
      case id
      case object
      case created
      case ownedBy = "owned_by"
    }
  }

  public init(modelID: String, created: Int = Int(Date().timeIntervalSince1970)) {
    self.object = "list"
    self.data = [
      ModelEntry(id: modelID, object: "model", created: created, ownedBy: "mlx-local")
    ]
  }
}

/// Response payload for `POST /v1/unload`.
public struct UnloadResponse: Codable, Sendable {
  public let unloaded: Bool
  public let rssMB: Int

  enum CodingKeys: String, CodingKey {
    case unloaded
    case rssMB = "rss_mb"
  }
}

/// OpenAI-compatible error envelope.
public struct OpenAIErrorResponse: Codable, Sendable {
  public let error: ErrorBody

  public struct ErrorBody: Codable, Sendable {
    public let message: String
    public let type: String
    public let code: String?
  }

  public init(message: String, type: String = "server_error", code: String? = nil) {
    self.error = ErrorBody(message: message, type: type, code: code)
  }
}

/// OpenAI-compatible `POST /v1/chat/completions` request payload.
public struct ChatCompletionRequest: Codable, Sendable {
  public let model: String?
  public let messages: [ChatMessage]
  public let temperature: Double?
  public let topP: Double?
  public let maxTokens: Int?
  public let stream: Bool?
  public let responseFormat: ResponseFormat?

  enum CodingKeys: String, CodingKey {
    case model
    case messages
    case temperature
    case topP = "top_p"
    case maxTokens = "max_tokens"
    case stream
    case responseFormat = "response_format"
  }

  public struct ChatMessage: Codable, Sendable {
    public let role: String
    public let content: MessageContent

    /// Supports both plain string content and OpenAI multi-part text arrays.
    public enum MessageContent: Codable, Sendable {
      case text(String)
      case parts([Part])

      public struct Part: Codable, Sendable {
        public let type: String
        public let text: String?
      }

      public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let text = try? container.decode(String.self) {
          self = .text(text)
          return
        }
        if let parts = try? container.decode([Part].self) {
          self = .parts(parts)
          return
        }
        if container.decodeNil() {
          self = .text("")
          return
        }
        throw DecodingError.typeMismatch(
          String.self,
          DecodingError.Context(
            codingPath: decoder.codingPath,
            debugDescription: "Expected message content string or array of parts"
          )
        )
      }

      public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .text(let value):
          try container.encode(value)
        case .parts(let value):
          try container.encode(value)
        }
      }

      public var plainText: String {
        switch self {
        case .text(let value):
          return value
        case .parts(let parts):
          return parts.compactMap(\.text).joined(separator: "\n")
        }
      }
    }
  }

  public struct ResponseFormat: Codable, Sendable {
    public let type: String
  }

  /// True when the caller requested `response_format: {type: "json_object"}`.
  public var wantsJSONObject: Bool {
    responseFormat?.type == "json_object"
  }
}

/// Non-streaming response payload for `POST /v1/chat/completions`.
public struct ChatCompletionResponse: Codable, Sendable {
  public let id: String
  public let object: String
  public let created: Int
  public let model: String
  public let choices: [Choice]
  public let usage: Usage
  public let timings: Timings

  public struct Choice: Codable, Sendable {
    public let index: Int
    public let message: Message
    public let finishReason: String

    enum CodingKeys: String, CodingKey {
      case index
      case message
      case finishReason = "finish_reason"
    }
  }

  public struct Message: Codable, Sendable {
    public let role: String
    public let content: String
    public let reasoningContent: String?

    enum CodingKeys: String, CodingKey {
      case role
      case content
      case reasoningContent = "reasoning_content"
    }
  }

  public struct Usage: Codable, Sendable {
    public let promptTokens: Int
    public let completionTokens: Int
    public let totalTokens: Int

    enum CodingKeys: String, CodingKey {
      case promptTokens = "prompt_tokens"
      case completionTokens = "completion_tokens"
      case totalTokens = "total_tokens"
    }
  }

  public struct Timings: Codable, Sendable {
    public let promptMS: Double
    public let predictedMS: Double
    public let predictedPerSecond: Double

    enum CodingKeys: String, CodingKey {
      case promptMS = "prompt_ms"
      case predictedMS = "predicted_ms"
      case predictedPerSecond = "predicted_per_second"
    }
  }
}

/// SSE delta payload for streaming `POST /v1/chat/completions`.
public struct ChatCompletionChunk: Codable, Sendable {
  public let id: String
  public let object: String
  public let created: Int
  public let model: String
  public let choices: [Choice]

  public struct Choice: Codable, Sendable {
    public let index: Int
    public let delta: Delta
    public let finishReason: String?

    enum CodingKeys: String, CodingKey {
      case index
      case delta
      case finishReason = "finish_reason"
    }
  }

  public struct Delta: Codable, Sendable {
    public let role: String?
    public let content: String?
    public let reasoningContent: String?

    enum CodingKeys: String, CodingKey {
      case role
      case content
      case reasoningContent = "reasoning_content"
    }
  }
}

/// Encodes a Codable value as compact SSE `data: <json>\n\n`.
public func formatSSEData<T: Encodable>(_ value: T, encoder: JSONEncoder) -> Data {
  guard let json = try? encoder.encode(value),
    let line = String(data: json, encoding: .utf8)
  else {
    return Data()
  }
  return Data("data: \(line)\n\n".utf8)
}

/// Prepares chat messages, injecting a strict JSON instruction when requested.
public func normalizedPromptMessages(
  from request: ChatCompletionRequest
) -> [(role: String, content: String)] {
  var messages = request.messages.map { ($0.role.lowercased(), $0.content.plainText) }
  guard request.wantsJSONObject else { return messages }

  let jsonRule =
    "Respond with a single valid JSON object only. Do not include markdown fences or extra text."
  if let systemIndex = messages.firstIndex(where: { $0.0 == "system" }) {
    let existing = messages[systemIndex].1
    messages[systemIndex] = ("system", existing.isEmpty ? jsonRule : "\(existing)\n\n\(jsonRule)")
  } else {
    messages.insert(("system", jsonRule), at: 0)
  }
  return messages
}
