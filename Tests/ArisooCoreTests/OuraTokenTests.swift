import Foundation
import Synchronization
import Testing

@testable import ArisooCore

@Suite
struct OuraTokenTests {
  @Test
  func singleFlightUsesRecordedIssuerAndDoesNotSpendAgainAfterSubjectMismatch() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "oura-test-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = Store()
    let probe = Probe()
    let client = OuraClient { request in await probe.send(request) }
    let manager = try OuraTokenManager(
      tenant: "alpha", stateDirectory: directory, storage: store, client: client,
      clientID: "test-client", clientSecret: "test-secret")
    let original = OuraGrant(
      accessToken: "test-old-access", refreshToken: "test-old-refresh", subject: "subject-alpha",
      tokenURL: OuraIssuer.moi.tokenURL, expiresAt: .distantPast)
    try store.put("oura.alpha.oauth", value: String(decoding: JSONEncoder().encode(original), as: UTF8.self))

    let results = try await withThrowingTaskGroup(of: OuraGrant.self) { group in
      for _ in 0..<12 {
        group.addTask { try await manager.accessGrant() }
      }
      return try await group.reduce(into: [OuraGrant]()) { $0.append($1) }
    }
    #expect(Set(results.map(\.generation)).count == 1)
    #expect(await probe.requests == 1)
    #expect(await probe.lastEndpoint == OuraIssuer.moi.tokenURL)
    #expect(await probe.userAgentWasPresent)
    let fresh = try #require(results.first)

    await probe.setSubject("different-subject")
    await #expect(throws: OuraError.subjectMismatch) {
      try await manager.accessGrant(replacing: fresh.generation)
    }
    #expect(await probe.requests == 2)
    await #expect(throws: OuraError.refreshIndeterminate) { try await manager.accessGrant() }
    #expect(await probe.requests == 2)
    let stored = try #require(try store.load("oura.alpha.oauth"))
    #expect(try JSONDecoder().decode(OuraGrant.self, from: Data(stored.utf8)) == fresh)
    let journal = try String(
      contentsOf: directory.appending(path: "oura/tenant-alpha.refresh.json"), encoding: .utf8)
    #expect(journal.contains("indeterminate"))
    #expect(!journal.contains("test-new-refresh"))
    #expect(!journal.contains("different-subject"))
  }

  @Test
  func rejectsDuplicateSubjectAndUnknownIssuer() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "oura-test-\(UUID())")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = Store()
    let probe = Probe()
    let original = OuraGrant(
      accessToken: "test-old-access", refreshToken: "test-old-refresh", subject: "subject-alpha",
      tokenURL: OuraIssuer.cloud.tokenURL, expiresAt: .distantFuture)
    try store.put("oura.beta.oauth", value: String(decoding: JSONEncoder().encode(original), as: UTF8.self))
    let manager = try OuraTokenManager(
      tenant: "alpha", stateDirectory: directory, storage: store, client: OuraClient { request in await probe.send(request) },
      clientID: "test-client", clientSecret: "test-secret")
    await #expect(throws: OuraError.duplicateSubject) {
      try await manager.authorize(code: "test-code", issuer: .cloud,
        redirectURI: "http://127.0.0.1:8765/oura-callback", configuredTenants: ["alpha", "beta"])
    }
    #expect(try store.load("oura.alpha.oauth") == nil)
    #expect(throws: OuraError.invalidIssuer) {
      try OuraIssuer(callbackIssuer: "https://moi.ouraring.com.example.org")
    }
  }

  private final class Store: OuraGrantStorage {
    private let storage = Mutex([String: String]())
    func load(_ key: String) throws -> String? { storage.withLock { $0[key] } }
    func put(_ key: String, value: String) throws { storage.withLock { $0[key] = value } }
    func preflight() throws {}
  }

  private actor Probe {
    var requests = 0
    var lastEndpoint: URL?
    var userAgentWasPresent = false
    var subject = "subject-alpha"

    func setSubject(_ id: String) { subject = id }

    func send(_ request: URLRequest) -> (Data, Int) {
      userAgentWasPresent = request.value(forHTTPHeaderField: "User-Agent")?.isEmpty == false
      if request.httpMethod == "POST" {
        requests += 1
        lastEndpoint = request.url
        return (Data(#"{"access_token":"test-new-access","refresh_token":"test-new-refresh","expires_in":3600}"#.utf8), 200)
      }
      return (Data("{\"id\":\"\(subject)\"}".utf8), 200)
    }
  }
}
