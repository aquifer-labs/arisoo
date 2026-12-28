import Dispatch
import Foundation
import Network

/// Parsed HTTP/1.1 request envelope.
public struct HTTPRequest: Sendable {
  public let method: String
  public let path: String
  public let headers: [String: String]
  public let body: Data
}

/// Incremental HTTP/1.1 parser supporting Content-Length request bodies.
public enum HTTPParser {
  private static let headerDelimiter = Data("\r\n\r\n".utf8)
  public static let maxHeaderBytes = 64 * 1024
  public static let maxBodyBytes = 16 * 1024 * 1024

  public enum ParseResult: Sendable {
    case incomplete
    case complete(HTTPRequest)
    case error(String)
  }

  public static func parse(buffer: Data) -> ParseResult {
    guard let delimiterRange = buffer.range(of: headerDelimiter) else {
      return buffer.count > maxHeaderBytes ? .error("Header too large") : .incomplete
    }

    let headerData = buffer[..<delimiterRange.lowerBound]
    guard let headerText = String(data: headerData, encoding: .utf8) else {
      return .error("Invalid header encoding")
    }

    let lines = headerText.components(separatedBy: "\r\n")
    guard let requestLine = lines.first else {
      return .error("Missing request line")
    }
    let parts = requestLine.split(separator: " ")
    guard parts.count >= 2 else {
      return .error("Malformed request line")
    }

    var headers: [String: String] = [:]
    for line in lines.dropFirst() {
      guard let colon = line.firstIndex(of: ":") else { continue }
      let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
      let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
      headers[name] = value
    }

    let contentLength = headers["content-length"].flatMap(Int.init) ?? 0
    guard contentLength >= 0, contentLength <= maxBodyBytes else {
      return .error("Invalid or oversized Content-Length")
    }

    let bodyStart = delimiterRange.upperBound
    let available = buffer.count - bodyStart
    guard available >= contentLength else {
      return .incomplete
    }

    let body = buffer.subdata(in: bodyStart ..< (bodyStart + contentLength))
    let rawTarget = String(parts[1])
    let path = rawTarget.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawTarget
    return .complete(
      HTTPRequest(method: String(parts[0]).uppercased(), path: path, headers: headers, body: body)
    )
  }
}

/// Lightweight loopback HTTP/1.1 server built on `Network.framework`.
public final class HTTPServer: @unchecked Sendable {
  private let host: String
  private let port: UInt16
  private let modelID: String
  private let lifecycle: ModelLifecycleActor
  private let queue = DispatchQueue(label: "arisoo-mlx.http-server")
  private var listener: NWListener?

  private static let encoder: JSONEncoder = {
    let enc = JSONEncoder()
    enc.outputFormatting = [.withoutEscapingSlashes]
    return enc
  }()

  public init(
    host: String,
    port: UInt16,
    modelID: String,
    lifecycle: ModelLifecycleActor
  ) {
    self.host = host
    self.port = port
    self.modelID = modelID
    self.lifecycle = lifecycle
  }

  /// Starts listening on the configured host and port.
  public func start() throws {
    guard let nwPort = NWEndpoint.Port(rawValue: port) else {
      throw NSError(
        domain: "arisoo-mlx",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "Invalid port \(port)"]
      )
    }

    let params = NWParameters.tcp
    params.requiredLocalEndpoint = NWEndpoint.hostPort(
      host: NWEndpoint.Host(host),
      port: nwPort
    )
    params.allowLocalEndpointReuse = true

    let listener = try NWListener(using: params)
    listener.newConnectionHandler = { [weak self] connection in
      self?.accept(connection)
    }
    listener.stateUpdateHandler = { [host, port] state in
      if case .ready = state {
        FileHandle.standardError.write(
          Data("[arisoo-mlx] listening on http://\(host):\(port)\n".utf8)
        )
      }
      if case .failed(let error) = state {
        FileHandle.standardError.write(
          Data("[arisoo-mlx] listener failed: \(error)\n".utf8)
        )
      }
    }
    listener.start(queue: queue)
    self.listener = listener
  }

  public func stop() {
    listener?.cancel()
    listener = nil
  }

  private func accept(_ connection: NWConnection) {
    connection.start(queue: queue)
    receiveLoop(connection: connection, buffer: Data())
  }

  private func receiveLoop(connection: NWConnection, buffer: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) {
      [weak self] data, _, isComplete, error in
      guard let self else {
        connection.cancel()
        return
      }
      var nextBuffer = buffer
      if let data, !data.isEmpty {
        nextBuffer.append(data)
      }

      switch HTTPParser.parse(buffer: nextBuffer) {
      case .complete(let request):
        Task {
          await self.route(request: request, connection: connection)
        }
      case .error(let message):
        self.sendJSON(
          OpenAIErrorResponse(message: message, type: "invalid_request_error"),
          status: 400,
          statusText: "Bad Request",
          connection: connection
        )
      case .incomplete:
        if isComplete || error != nil {
          connection.cancel()
        } else {
          self.receiveLoop(connection: connection, buffer: nextBuffer)
        }
      }
    }
  }

  private func route(request: HTTPRequest, connection: NWConnection) async {
    switch (request.method, request.path) {
    case ("GET", "/health"):
      let health = await lifecycle.healthStatus()
      sendJSON(health, status: 200, statusText: "OK", connection: connection)

    case ("GET", "/v1/models"):
      sendJSON(
        ModelsListResponse(modelID: modelID),
        status: 200,
        statusText: "OK",
        connection: connection
      )

    case ("POST", "/v1/unload"):
      let result = await lifecycle.unload()
      sendJSON(result, status: 200, statusText: "OK", connection: connection)

    case ("POST", "/v1/chat/completions"):
      await handleChatCompletions(request: request, connection: connection)

    default:
      sendJSON(
        OpenAIErrorResponse(
          message: "Route not found: \(request.method) \(request.path)",
          type: "invalid_request_error"
        ),
        status: 404,
        statusText: "Not Found",
        connection: connection
      )
    }
  }

  private func handleChatCompletions(request: HTTPRequest, connection: NWConnection) async {
    let chatRequest: ChatCompletionRequest
    do {
      chatRequest = try JSONDecoder().decode(ChatCompletionRequest.self, from: request.body)
    } catch {
      sendJSON(
        OpenAIErrorResponse(
          message: "Invalid JSON body: \(error.localizedDescription)",
          type: "invalid_request_error"
        ),
        status: 400,
        statusText: "Bad Request",
        connection: connection
      )
      return
    }

    let responseID = "chatcmpl-\(UUID().uuidString.prefix(12).lowercased())"
    let created = Int(Date().timeIntervalSince1970)
    let resolvedModel = chatRequest.model ?? modelID

    if chatRequest.stream == true {
      await streamChatCompletion(
        chatRequest: chatRequest,
        responseID: responseID,
        created: created,
        resolvedModel: resolvedModel,
        connection: connection
      )
      return
    }

    let contentBox = TextBox()
    let reasoningBox = TextBox()
    do {
      let metrics = try await lifecycle.generateChat(
        request: chatRequest,
        onContent: { contentBox.append($0) },
        onReasoning: { reasoningBox.append($0) }
      )
      let promptMS = metrics.promptTime * 1000
      let predictedMS = metrics.generateTime * 1000
      let tokPerSec =
        metrics.generateTime > 0 ? Double(metrics.completionTokens) / metrics.generateTime : 0
      let reasoning = reasoningBox.text
      let payload = ChatCompletionResponse(
        id: responseID,
        object: "chat.completion",
        created: created,
        model: resolvedModel,
        choices: [
          .init(
            index: 0,
            message: .init(
              role: "assistant",
              content: contentBox.text,
              reasoningContent: reasoning.isEmpty ? nil : reasoning
            ),
            finishReason: metrics.finishReason
          )
        ],
        usage: .init(
          promptTokens: metrics.promptTokens,
          completionTokens: metrics.completionTokens,
          totalTokens: metrics.promptTokens + metrics.completionTokens
        ),
        timings: .init(
          promptMS: (promptMS * 10).rounded() / 10,
          predictedMS: (predictedMS * 10).rounded() / 10,
          predictedPerSecond: (tokPerSec * 100).rounded() / 100
        )
      )
      sendJSON(payload, status: 200, statusText: "OK", connection: connection)
    } catch let gateError as HardwareGateError {
      sendJSON(
        OpenAIErrorResponse(message: gateError.description, type: "service_unavailable"),
        status: 503,
        statusText: "Service Unavailable",
        connection: connection
      )
    } catch let lifecycleError as ModelLifecycleError {
      let isClient =
        if case .emptyMessages = lifecycleError { true } else { false }
      sendJSON(
        OpenAIErrorResponse(
          message: lifecycleError.description,
          type: isClient ? "invalid_request_error" : "service_unavailable"
        ),
        status: isClient ? 400 : 503,
        statusText: isClient ? "Bad Request" : "Service Unavailable",
        connection: connection
      )
    } catch {
      sendJSON(
        OpenAIErrorResponse(message: error.localizedDescription),
        status: 500,
        statusText: "Internal Server Error",
        connection: connection
      )
    }
  }

  private func streamChatCompletion(
    chatRequest: ChatCompletionRequest,
    responseID: String,
    created: Int,
    resolvedModel: String,
    connection: NWConnection
  ) async {
    let header =
      "HTTP/1.1 200 OK\r\n"
      + "Content-Type: text/event-stream; charset=utf-8\r\n"
      + "Cache-Control: no-cache\r\n"
      + "Connection: close\r\n\r\n"
    let roleChunk = ChatCompletionChunk(
      id: responseID,
      object: "chat.completion.chunk",
      created: created,
      model: resolvedModel,
      choices: [.init(index: 0, delta: .init(role: "assistant", content: nil, reasoningContent: nil), finishReason: nil)]
    )

    let streamHeader = Data(header.utf8) + formatSSEData(roleChunk, encoder: Self.encoder)
    connection.send(content: streamHeader, completion: .idempotent)

    do {
      let metrics = try await lifecycle.generateChat(
        request: chatRequest,
        onContent: { text in
          let chunk = ChatCompletionChunk(
            id: responseID,
            object: "chat.completion.chunk",
            created: created,
            model: resolvedModel,
            choices: [
              .init(
                index: 0,
                delta: .init(role: nil, content: text, reasoningContent: nil),
                finishReason: nil
              )
            ]
          )
          connection.send(content: formatSSEData(chunk, encoder: Self.encoder), completion: .idempotent)
        },
        onReasoning: { thought in
          let chunk = ChatCompletionChunk(
            id: responseID,
            object: "chat.completion.chunk",
            created: created,
            model: resolvedModel,
            choices: [
              .init(
                index: 0,
                delta: .init(role: nil, content: nil, reasoningContent: thought),
                finishReason: nil
              )
            ]
          )
          connection.send(content: formatSSEData(chunk, encoder: Self.encoder), completion: .idempotent)
        }
      )

      let finalChunk = ChatCompletionChunk(
        id: responseID,
        object: "chat.completion.chunk",
        created: created,
        model: resolvedModel,
        choices: [
          .init(
            index: 0,
            delta: .init(role: nil, content: nil, reasoningContent: nil),
            finishReason: metrics.finishReason
          )
        ]
      )
      let tail = formatSSEData(finalChunk, encoder: Self.encoder) + Data("data: [DONE]\n\n".utf8)
      connection.send(
        content: tail,
        contentContext: .finalMessage,
        isComplete: true,
        completion: .contentProcessed { _ in connection.cancel() }
      )
    } catch {
      let errPayload = formatSSEData(
        OpenAIErrorResponse(message: error.localizedDescription),
        encoder: Self.encoder
      ) + Data("data: [DONE]\n\n".utf8)
      connection.send(
        content: errPayload,
        contentContext: .finalMessage,
        isComplete: true,
        completion: .contentProcessed { _ in connection.cancel() }
      )
    }
  }

  private func sendJSON<T: Encodable>(
    _ payload: T,
    status: Int,
    statusText: String,
    connection: NWConnection
  ) {
    let body = (try? Self.encoder.encode(payload)) ?? Data("{}".utf8)
    let header =
      "HTTP/1.1 \(status) \(statusText)\r\n"
      + "Content-Type: application/json; charset=utf-8\r\n"
      + "Content-Length: \(body.count)\r\n"
      + "Connection: close\r\n\r\n"
    var response = Data(header.utf8)
    response.append(body)
    connection.send(
      content: response,
      contentContext: .finalMessage,
      isComplete: true,
      completion: .contentProcessed { _ in connection.cancel() }
    )
  }
}

private final class TextBox: @unchecked Sendable {
  private let lock = NSLock()
  private var buffer = ""

  var text: String {
    lock.lock()
    defer { lock.unlock() }
    return buffer
  }

  func append(_ chunk: String) {
    lock.lock()
    buffer.append(chunk)
    lock.unlock()
  }
}
