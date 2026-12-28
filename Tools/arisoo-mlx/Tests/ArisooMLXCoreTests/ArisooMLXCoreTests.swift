import Foundation
import Testing
@testable import ArisooMLXCore

@Suite("ArisooMLXCore")
struct ArisooMLXCoreTests {
  @Test("CLI defaults and overrides")
  func cliParsing() throws {
    let defaults = try CLIOptions.parse(arguments: [])
    #expect(defaults.host == "127.0.0.1")
    #expect(defaults.port == 8080)
    #expect(defaults.idleUnloadSecs == 180)
    #expect(defaults.minFreeRAMMB == 7500)

    let custom = try CLIOptions.parse(arguments: [
      "--host", "127.0.0.1",
      "--port", "8099",
      "--model", "mlx-community/gemma-4-e2b-it-4bit",
      "--idle-unload-secs", "60",
      "--min-free-ram-mb", "4096",
    ])
    #expect(custom.port == 8099)
    #expect(custom.model == "mlx-community/gemma-4-e2b-it-4bit")
    #expect(custom.idleUnloadSecs == 60)
    #expect(custom.minFreeRAMMB == 4096)
  }

  @Test("HTTP parser handles Content-Length and query strings")
  func httpParser() {
    let raw =
      "POST /v1/chat/completions?foo=bar HTTP/1.1\r\n"
      + "Host: 127.0.0.1:8080\r\n"
      + "Content-Length: 13\r\n\r\n"
      + "{\"test\":true}"
    guard case .complete(let request) = HTTPParser.parse(buffer: Data(raw.utf8)) else {
      Issue.record("Expected complete HTTP request")
      return
    }
    #expect(request.method == "POST")
    #expect(request.path == "/v1/chat/completions")
    #expect(String(data: request.body, encoding: .utf8) == "{\"test\":true}")
  }

  @Test("JSON response format injects strict system instruction")
  func jsonInstructionInjection() throws {
    let raw = """
    {"messages":[{"role":"user","content":"Hello"}],"response_format":{"type":"json_object"}}
    """
    let req = try JSONDecoder().decode(ChatCompletionRequest.self, from: Data(raw.utf8))
    #expect(req.wantsJSONObject)
    let msgs = normalizedPromptMessages(from: req)
    #expect(msgs.count == 2)
    #expect(msgs[0].role == "system")
    #expect(msgs[0].content.contains("valid JSON object"))
  }

  @Test("HardwareGuard reports positive RAM and valid RSS")
  func hardwareSnapshot() {
    let snap = HardwareGuard(minFreeRAMMB: 1).snapshot()
    #expect(snap.freeRAMMB > 0)
    #expect(HardwareGuard.residentMemoryMB() > 0)
  }
}
