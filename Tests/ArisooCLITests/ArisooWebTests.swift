import ArisooCore
import ArisooSQL
@testable import ArisooWeb
import Darwin
import Dispatch
import Foundation
import Testing

@Suite
struct ArisooWebTests {
  // Opt in only when the test environment forbids listening on loopback.
  private static let useSocketPair = ProcessInfo.processInfo.environment[
    "ARISOO_WEB_TEST_SOCKETPAIR"
  ] == "1"

  @Test
  func embeddedPage() async throws {
    let reply = try await request("/")
    try #require(reply.status == 200)
    #expect(reply.headers["content-type"] == "text/html; charset=utf-8")
    let csp = try #require(reply.headers["content-security-policy"])
    #expect(csp.contains("frame-ancestors 'none'"))
    #expect(csp.contains("script-src 'self' 'unsafe-inline'"))
    #expect(csp.contains("manifest-src 'self'"))
    #expect(csp.contains("worker-src 'self'"))
    #expect(!csp.contains("http://"))
    #expect(!csp.contains("https://"))
    let html = String(decoding: reply.body, as: UTF8.self)
    #expect(html.hasPrefix("<!doctype html>"))
    #expect(html.contains("<h1 class=\"home-title\">Arisoo &lt;local&gt; &amp; ops</h1>"))
    for tab in ["tab-home", "tab-assets", "tab-workbench", "tab-pipelines", "tab-memory", "tab-settings"] {
      #expect(html.contains(tab))
    }
    for id in [
      "mobile-topbar", "mobile-page-title", "mobile-cmd-btn", "bottom-tab-bar",
      "btab-home", "btab-assets", "btab-workbench", "btab-pipelines", "btab-more",
      "sheet-bg", "sheet-panel", "sheet-handle", "sheet-title", "sheet-close", "sheet-body",
      "more-sheet", "offline-banner", "sw-update-banner", "sw-update-btn", "sw-dismiss-btn",
      "asset-domains-btn", "asset-inspector-btn", "wb-schemas-btn", "pipe-inspector-btn",
      "mem-filters-btn", "mem-reader-btn", "set-nav-btn", "data-sec=\"appearance\"",
    ] {
      #expect(html.contains(id))
    }
    #expect(html.contains("viewport-fit=cover"))
    #expect(html.contains("apple-mobile-web-app-capable"))
    #expect(html.contains("prefers-color-scheme"))
    #expect(html.contains("prefers-reduced-motion"))
    #expect(html.contains("<script>"))
    #expect(!html.contains("<script "))
    let linkRegex = try NSRegularExpression(pattern: #"<link\b[^>]*>"#)
    let linkMatches = linkRegex.matches(
      in: html, range: NSRange(html.startIndex..., in: html)
    )
    #expect(!linkMatches.isEmpty)
    let hrefRegex = try NSRegularExpression(pattern: #"href="([^"]*)""#)
    var linkHrefs: [String] = []
    for match in linkMatches {
      let tagRange = try #require(Range(match.range, in: html))
      let tag = String(html[tagRange])
      let hrefMatch = try #require(hrefRegex.firstMatch(
        in: tag, range: NSRange(tag.startIndex..., in: tag)
      ))
      let hrefRange = try #require(Range(hrefMatch.range(at: 1), in: tag))
      let href = String(tag[hrefRange])
      #expect(href.hasPrefix("/"))
      #expect(!href.hasPrefix("//"))
      #expect(!href.contains("://"))
      linkHrefs.append(href)
    }
    #expect(linkHrefs.contains("/manifest.webmanifest"))
    #expect(linkHrefs.contains("/apple-touch-icon.png"))
    #expect(linkHrefs.contains("/icon-192.png"))
    #expect(linkHrefs.contains("/favicon.ico"))
    #expect(linkHrefs.contains("/favicon-32.png"))
    #expect(html.contains("<link rel=\"icon\" href=\"/favicon.ico\" sizes=\"any\">"))
    #expect(html.contains("<link rel=\"icon\" type=\"image/png\" sizes=\"32x32\" href=\"/favicon-32.png\">"))
    #expect(html.contains("<link rel=\"icon\" type=\"image/png\" sizes=\"192x192\" href=\"/icon-192.png\">"))
    #expect(!html.contains("<select"))
    #expect(!html.contains("window.confirm"))
    #expect(!html.contains("innerHTML"))
    #expect(!html.contains(".r-halo"))
    #expect(!html.contains("r-halo"))
    #expect(html.contains("brand-home-btn"))
    #expect(html.contains("brand-home-desktop"))
    #expect(html.contains("brand-home-mobile"))
    #expect(html.contains("river-viewport"))
    #expect(html.contains("backdrop-filter"))
    #expect(html.contains("glass-strong"))
    #expect(html.contains("rail-nav"))
    #expect(html.contains("river-edge"))
    #expect(html.contains("wb-textarea"))
    #expect(html.contains("splitSqlStatements"))
    #expect(html.contains("wb-stmt-badge"))
    #expect(html.contains("pipe-detail-view"))
    #expect(html.contains("openPipelineDetail"))
    #expect(html.contains("log-viewer-bg"))
    #expect(html.contains("openRunLogViewer"))
    #expect(html.contains("lv-streams"))
    #expect(html.contains("lv-search"))
    #expect(html.contains("lv-wrap"))
    #expect(html.contains("lv-autoscroll"))
    #expect(html.contains("cmd-sheet"))
    #expect(html.contains("gantt-bar"))
    #expect(html.contains("lb-opt"))
    #expect(html.contains("domain"))
    #expect(html.contains("xcom"))
    #expect(html.contains("secrets"))
    #expect(html.contains("variables"))
    #expect(html.contains("[hidden] { display: none !important; }"))
    #expect(html.contains("width: 100%; max-width: none;"))
    #expect(html.contains("Cost Flow"))
    #expect(html.contains("#0047A0"))
    #expect(html.contains("#CD2E3A"))
    #expect(html.contains("#1C1F26"))
    #expect(html.contains("#5B5BD6"))
    #expect(!html.contains("#7C6BF5"))
    #expect(html.contains("wb-catalog-lb"))
    #expect(html.contains("wb-caret-mirror"))
    #expect(html.contains("sheet-handle-wrap"))
    #expect(html.contains("set-nav-pills"))
    #expect(html.contains("data-sec=\"access\""))
    #expect(html.contains("mg-focus-btn"))
    #expect(html.contains("mg-reset"))
    #expect(html.contains("mg-back-all"))
    #expect(html.contains("mg-physics-toggle"))
    #expect(html.contains("mg-source-toggle"))
    #expect(html.contains("mg-mode-toggle"))
    #expect(html.contains("data-gmode=\"type\""))
    #expect(html.contains("data-gmode=\"community\""))
    #expect(html.contains("data-gmode=\"insights\""))
    #expect(html.contains("lastShownLabels"))
    #expect(html.contains("labelWidthCache"))
    #expect(html.contains("wiki-view-wrap"))
    #expect(html.contains("wiki-lint-panel"))
    #expect(html.contains("wiki-tree-list"))
    #expect(html.contains("graphify-badge"))
    #expect(html.contains("wikilink-btn"))
    #expect(html.contains("api('wiki/"))
    #expect(html.contains("data-sec=\"connectors\""))
    #expect(html.contains("api('connectors')"))
    #expect(html.contains("ar-c1"))
    #expect(html.contains("am-c1"))
    #expect(html.contains("#2F6FD4"))
    #expect(html.contains("Flow &amp; Lifecycle"))
    #expect(html.contains("mem-telemetry-wrap"))
    #expect(html.contains("mem-timeline-wrap"))
    #expect(html.contains("mem-graph-canvas"))
    #expect(html.contains("EventSource('/api/memory/stream')"))
    #expect(html.contains("memory/telemetry"))
    #expect(html.contains("freshness/slas"))
    #expect(html.contains("secrets/reveal"))
    #expect(html.contains("mcp/profiles"))
    #expect(html.contains("arisoo_web_memory_token"))
    #expect(html.contains("subpixel-antialiased"))
    #expect(html.contains("formatSqlIdent"))
    #expect(html.contains("mem-graph-wrap"))
    #expect(html.contains("mem-inspector"))
    #expect(html.contains("asset-propose-btn"))
    #expect(html.contains("sql-completions"))
    #expect(html.contains("memory/revise"))
    #expect(!html.contains("YQL"))
    // v0.5.1 UI/layout/click fixes, perf guards, and Official Plugin System
    #expect(html.contains("rail-plugins"))
    #expect(html.contains("space-plugin-openbot"))
    #expect(html.contains("Plugins &amp; Connectors"))
    #expect(html.contains("mem-graph-footer"))
    #expect(html.contains("button, a, input, select, textarea, [role=\"button\"], .mem-graph-topbar, .mem-graph-nav, .mg-insights-strip"))
    #expect(html.contains("Math.min(2.0, window.devicePixelRatio || 1)"))
    #expect(html.contains("state.memGraphZoom = 1;"))
    #expect(html.contains("state.memPhysicsPaused = false;"))
    #expect(html.contains("memFacetsCache"))
    #expect(html.contains("api('plugins')"))
    #expect(html.contains("api('plugins/pin'"))
    #expect(!html.contains(".attn-row > div {"))
    #expect(html.contains(".attn-row > :first-child"))
    // v0.5.3 Telegram UX/UI fixes + 5-tab OpenBot workspace
    #expect(html.contains(".sheet-body > .ob-reader"))
    #expect(html.contains("lb-menu.align-right"))
    #expect(html.contains("toast-msg"))
    #expect(html.contains("SELECT doc_id, doc_title, corpus, source_uri, sha256, ingest_status, _loaded_at FROM raw.docs__evidence"))
    #expect(!html.contains("SELECT document_id, digest, kind FROM raw.docs__evidence"))
    for view in ["overview", "routines", "agents", "mcp", "usage"] {
      #expect(html.contains("data-obview=\"\(view)\""))
    }
    for route in ["/overview", "/runs?limit=100", "/mcp", "/usage?days=", "/instructions", "/settings", "/profile", "/messages", "/deliveries/", "/pending", "/context/clear"] {
      #expect(html.contains(route))
    }
    #expect(html.contains("ob-spark"))
    #expect(html.contains("ob-matrix-wrap"))
    #expect(html.contains("ob-new-routine-btn"))
    #expect(html.contains("Loading memory graph…"))
    #expect(!html.contains("rail-plugin-badge"))
    // v0.5.4 PWA, Graph ResizeObserver, Decoupled Memory, Wiki & Deep OpenBot
    #expect(html.contains("mobile-back-btn"))
    #expect(html.contains("ResizeObserver"))
    #expect(html.contains("ego_hops"))
    #expect(html.contains("mg-ego-hops"))
    #expect(html.contains("Show diagnostic"))
    #expect(html.contains("skel-card"))
    #expect(html.contains("display-mode: standalone"))
    #expect(html.contains("100dvh"))
    #expect(!html.contains("100lvh"))
    #expect(html.contains("backdrop-filter: none !important"))
    // v0.5.5 hash routing, live pipeline detail polling, RU/EN toggle, doc preview, OpenBot chat & ACLs
    #expect(html.contains("applyHashRoute"))
    #expect(html.contains("startPipelineDetailPolling"))
    #expect(html.contains("pipe-live-elapsed-badge"))
    #expect(html.contains("mem-lang-toggle"))
    #expect(html.contains("memory/translate"))
    #expect(html.contains("openDocPreviewDrawer"))
    #expect(html.contains("docs/resolve?ref="))
    #expect(html.contains("mergeWorkItemsByCanonical"))
    #expect(html.contains("wi-dag-empty"))
    #expect(html.contains("wi-evidence"))
    #expect(html.contains("ob-thread-shell"))
    #expect(html.contains("ob-composer-pinned"))
    #expect(html.contains("ob-jump-latest"))
    #expect(html.contains("ob-acl-controls"))
    #expect(html.contains("mono-scroll"))
    #expect(html.contains("/catalog"))
    #expect(html.contains("/access"))
    #expect(html.contains("/test"))
    #expect(html.contains("relatedMemoryIDs"))
    #expect(html.contains("backlinks"))
    #expect(html.contains("data-obview=\"threads\""))
    #expect(html.contains("/threads?limit=50"))
    #expect(html.contains("/threads/"))
    #expect(html.contains("/runs/"))
    #expect(html.contains("/trigger"))
    #expect(html.contains("live_control"))
    #expect(html.contains("mutations_disabled"))
    #expect(html.contains("local_scripts_off"))
    #expect(html.contains("webhookReceipts"))
    #expect(html.contains("Run Now"))
    #expect(html.contains("+ Teammate"))
    #expect(html.contains("Filter: "))

  }

  @Test
  func pwaEndpointsAndServiceWorkerPrivacy() async throws {
    let manifestReply = try await request("/manifest.webmanifest")
    #expect(manifestReply.status == 200)
    #expect(manifestReply.headers["content-type"] == "application/manifest+json; charset=utf-8")
    #expect(manifestReply.headers["cache-control"] == "no-cache")
    #expect(manifestReply.headers["x-content-type-options"] == "nosniff")
    let manifest = try JSONValue.parse(data: manifestReply.body).objectValue
    #expect(manifest?["short_name"] == .string("Arisoo"))
    #expect(manifest?["name"] == .string("Arisoo · Arisoo <local> & ops"))
    #expect(manifest?["start_url"] == .string("/"))
    #expect(manifest?["scope"] == .string("/"))
    #expect(manifest?["display"] == .string("standalone"))
    let icons = try #require(manifest?["icons"]?.arrayValue)
    #expect(icons.contains { $0.objectValue?["src"] == .string("/icon-192.png") && $0.objectValue?["sizes"] == .string("192x192") })
    #expect(icons.contains { $0.objectValue?["src"] == .string("/icon-512.png") && $0.objectValue?["sizes"] == .string("512x512") })

    let headManifest = try await request("/manifest.webmanifest", method: "HEAD")
    #expect(headManifest.status == 200)
    #expect(headManifest.body.isEmpty)
    let postManifest = try await request("/manifest.webmanifest", method: "POST")
    #expect(postManifest.status == 405)
    #expect(postManifest.headers["allow"] == "GET, HEAD")

    let swReply = try await request("/sw.js")
    #expect(swReply.status == 200)
    #expect(swReply.headers["content-type"] == "application/javascript; charset=utf-8")
    #expect(swReply.headers["cache-control"] == "no-cache")
    #expect(swReply.headers["service-worker-allowed"] == "/")
    #expect(swReply.headers["x-content-type-options"] == "nosniff")
    let sw = String(decoding: swReply.body, as: UTF8.self)
    for required in [
      "arisoo-shell-v14", "arisoo-api-v2", "SKIP_WAITING", "PURGE_RUNTIME",
      "req.method !== 'GET'", "url.origin !== self.location.origin",
      "NEVER_CACHE_PREFIXES", "READ_API_ALLOWLIST",
      "/api/memory", "/api/wiki", "/api/connectors", "/api/docs", "/api/semantic", "/api/catalog",
      "/api/secrets", "/api/variables", "/api/xcom", "/api/sql", "/api/ops",
    ] {
      #expect(sw.contains(required))
    }
    // /api/semantic and /api/catalog MUST be in NEVER_CACHE_PREFIXES, not READ_API_ALLOWLIST.
    let allowlistBlock = sw.components(separatedBy: "const READ_API_ALLOWLIST = [").dropFirst().first?
      .components(separatedBy: "];").first ?? ""
    let neverCacheBlock = sw.components(separatedBy: "const NEVER_CACHE_PREFIXES = [").dropFirst().first?
      .components(separatedBy: "];").first ?? ""
    #expect(!allowlistBlock.contains("'/api/semantic'"))
    #expect(!allowlistBlock.contains("'/api/catalog'"))
    #expect(neverCacheBlock.contains("'/api/semantic'"))
    #expect(neverCacheBlock.contains("'/api/catalog'"))
    #expect(!sw.contains("arisoo-shell-v5"))
    let headSW = try await request("/sw.js", method: "HEAD")
    #expect(headSW.status == 200)
    #expect(headSW.body.isEmpty)
    let postSW = try await request("/sw.js", method: "POST")
    #expect(postSW.status == 405)
    #expect(postSW.headers["allow"] == "GET, HEAD")

    let pngMagic = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    for (path, expectedSize) in [
      ("/apple-touch-icon.png", UInt32(180)),
      ("/icon-192.png", UInt32(192)),
      ("/icon-512.png", UInt32(512)),
    ] {
      let icon = try await request(path)
      #expect(icon.status == 200)
      #expect(icon.headers["content-type"] == "image/png")
      #expect(icon.headers["cache-control"] == "public, max-age=86400")
      #expect(icon.headers["x-content-type-options"] == "nosniff")
      #expect(icon.body.prefix(8) == pngMagic)
      let bytes = [UInt8](icon.body)
      let width = UInt32(bytes[16]) << 24 | UInt32(bytes[17]) << 16 | UInt32(bytes[18]) << 8 | UInt32(bytes[19])
      let height = UInt32(bytes[20]) << 24 | UInt32(bytes[21]) << 16 | UInt32(bytes[22]) << 8 | UInt32(bytes[23])
      #expect(width == expectedSize)
      #expect(height == expectedSize)
      let headIcon = try await request(path, method: "HEAD")
      #expect(headIcon.status == 200)
      #expect(headIcon.body.isEmpty)
    }
  }

  @Test
  func allowsConfiguredHostAndHTTPSOrigin() async throws {
    let backend = MockWebBackend()
    var pair = [Int32](repeating: -1, count: 2)
    try #require(Darwin.socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
    let client = pair[0]
    let peer = pair[1]
    ArisooWebServer.serveClient(
      peer, using: backend, allowedHosts: ["arisoo.local.example"]
    ) { _ = Darwin.close(peer) }
    defer { _ = Darwin.close(client) }
    let body = #"{"sql":"$a = SELECT 1 AS x, 2 AS y; SELECT * WITHOUT (y) FROM $a"}"#
    let wire = "POST /api/sql/compile HTTP/1.1\r\n"
      + "Host: arisoo.local.example\r\n"
      + "Origin: https://arisoo.local.example\r\n"
      + "Content-Type: application/json\r\n"
      + "Content-Length: \(body.utf8.count)\r\n\r\n"
      + body
    try Data(wire.utf8).withUnsafeBytes { bytes in
      let base = try #require(bytes.baseAddress)
      var sent = 0
      while sent < bytes.count {
        let count = Darwin.send(client, base + sent, bytes.count - sent, 0)
        try #require(count > 0)
        sent += count
      }
    }
    _ = Darwin.shutdown(client, SHUT_WR)
    var response = Data()
    var buffer = [UInt8](repeating: 0, count: 8192)
    while true {
      let count = Darwin.recv(client, &buffer, buffer.count, 0)
      try #require(count >= 0)
      if count == 0 { break }
      response.append(contentsOf: buffer.prefix(count))
    }
    let reply = try Reply(response)
    let compiled = try reply.json().objectValue
    #expect(compiled?["sql"]?.stringValue?.contains("EXCLUDE (y)") == true)
    #expect(compiled?["sql"]?.stringValue?.contains("WITH a AS") == true)
  }

  @Test
  func lockedProxiedClientRejectedFromTenantCatalogsAndReceivesNoStore() async throws {
    let backend = MockWebBackend()

    func roundTrip(_ wire: String) throws -> Reply {
      var pair = [Int32](repeating: -1, count: 2)
      try #require(Darwin.socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
      let client = pair[0], peer = pair[1]
      ArisooWebServer.serveClient(peer, using: backend, allowedHosts: ["arisoo.local.example"]) {
        _ = Darwin.close(peer)
      }
      defer { _ = Darwin.close(client) }
      try Data(wire.utf8).withUnsafeBytes { bytes in
        let base = try #require(bytes.baseAddress)
        var sent = 0
        while sent < bytes.count {
          let n = Darwin.send(client, base + sent, bytes.count - sent, 0)
          try #require(n > 0)
          sent += n
        }
      }
      _ = Darwin.shutdown(client, SHUT_WR)
      var data = Data()
      var buf = [UInt8](repeating: 0, count: 8192)
      while true {
        let n = Darwin.recv(client, &buf, buf.count, 0)
        if n <= 0 { break }
        data.append(contentsOf: buf.prefix(n))
      }
      return try Reply(data)
    }

    let sqlBody = #"{"sql":"SELECT 42","catalog":"lake_principalwater","max_rows":5}"#
    let compileBody = #"{"sql":"SELECT 1","catalog":"lake_happyfox"}"#
    let explainBody = #"{"sql":"SELECT 1","catalog":"lake_principalwater","analyze":false}"#

    for wire in [
      "POST /api/sql HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 192.168.1.9\r\nContent-Length: \(sqlBody.utf8.count)\r\n\r\n\(sqlBody)",
      "POST /api/sql/query HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 192.168.1.9\r\nContent-Length: \(sqlBody.utf8.count)\r\n\r\n\(sqlBody)",
      "POST /api/sql/compile HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 192.168.1.9\r\nContent-Length: \(compileBody.utf8.count)\r\n\r\n\(compileBody)",
      "POST /api/sql/explain HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 192.168.1.9\r\nContent-Length: \(explainBody.utf8.count)\r\n\r\n\(explainBody)",
      "GET /api/catalog?catalog=lake_principalwater HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 192.168.1.9\r\n\r\n",
      "GET /api/schemas?catalog=lake_happyfox HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 192.168.1.9\r\n\r\n",
    ] {
      let res = try roundTrip(wire)
      #expect(res.status == 403, "Expected 403 for locked tenant catalog request: \(wire)")
    }

    // Shared catalog alias ("lake") remains allowed with Cache-Control: no-store.
    let sharedCat = try roundTrip(
      "GET /api/catalog?catalog=lake HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 192.168.1.9\r\n\r\n"
    )
    #expect(sharedCat.status == 200)
    #expect(sharedCat.headers["cache-control"] == "no-store")

    let semanticResp = try roundTrip(
      "GET /api/semantic HTTP/1.1\r\nHost: localhost\r\n\r\n"
    )
    #expect(semanticResp.status == 200)
    #expect(semanticResp.headers["cache-control"] == "no-store")

    let unlockedCat = try roundTrip(
      "GET /api/catalog HTTP/1.1\r\nHost: localhost\r\n\r\n"
    )
    #expect(unlockedCat.status == 200)
    #expect(unlockedCat.headers["cache-control"] == "no-store")
  }

  @Test
  func extendedControlPlaneEndpoints() async throws {
    let catalog = try await request("/api/catalog")
    #expect(try catalog.json().objectValue?["schemas"] != nil)
    let system = try await request("/api/system")
    #expect(try system.json().objectValue?["version"]?.stringValue == ArisooVersion.current)
    let audits = try await request("/api/audits")
    #expect(try audits.json().arrayValue?.isEmpty == true)
    let plan = try await request("/api/models/plan", method: "POST")
    #expect(try plan.json().objectValue?["plan"] == .array([]))
    let compile = try await request(
      "/api/sql/compile",
      method: "POST",
      body: #"{"sql":"$x = SELECT 1 AS a; SELECT * FROM $x"}"#
    )
    #expect(try compile.json().objectValue?["sql"]?.stringValue?.contains("WITH x AS") == true)
    let toggle = try await request(
      "/api/jobs/ops%2Fhost_metrics/toggle",
      method: "POST",
      body: #"{"enabled":false}"#
    )
    #expect(toggle.status == 500)
    let dags = try await request("/api/dags")
    #expect(try dags.json().arrayValue?.isEmpty == true)
    let xcom = try await request("/api/xcom")
    #expect(try xcom.json().arrayValue?.isEmpty == true)
    let vars = try await request("/api/variables")
    #expect(try vars.json().arrayValue?.isEmpty == true)
    let secrets = try await request("/api/secrets")
    #expect(try secrets.json().arrayValue?.isEmpty == true)
    let semantic = try await request("/api/semantic")
    #expect(try semantic.json().arrayValue?.isEmpty == true)
    let favicon = try await request("/favicon.ico")
    #expect(favicon.status == 200)
    #expect(favicon.headers["content-type"] == "image/x-icon")
    let icoBytes = Array(favicon.body.prefix(6))
    #expect(icoBytes == [0x00, 0x00, 0x01, 0x00, 0x02, 0x00])
    let favicon32 = try await request("/favicon-32.png")
    #expect(favicon32.status == 200)
    #expect(favicon32.headers["content-type"] == "image/png")
    let pngBytes = Array(favicon32.body.prefix(4))
    #expect(pngBytes == [0x89, 0x50, 0x4E, 0x47])
    let headRoot = try await request("/", method: "HEAD")
    #expect(headRoot.status == 200)
    #expect(headRoot.body.isEmpty)
    let headHealth = try await request("/api/health", method: "HEAD")
    #expect(headHealth.status == 200)
    #expect(headHealth.body.isEmpty)
  }

  @Test
  func memoryUnlockGateEnforcesProxyCookie() async throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("arisoo-web-mem-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = FileMemoryStore(file: dir.appendingPathComponent("mem.json"))
    _ = try await store.create(MemoryCreateRequest(
      collection: "public", namespace: "team/ops", content: "Shared note", tags: ["ops"]
    ))
    _ = try await store.create(MemoryCreateRequest(
      collection: "secret", namespace: "me/private", content: "Private note", tags: ["priv"]
    ))
    let backend = GatedMemoryWebBackend(store: store)

    func roundTrip(_ wire: String) throws -> Reply {
      var pair = [Int32](repeating: -1, count: 2)
      try #require(Darwin.socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
      let client = pair[0], peer = pair[1]
      ArisooWebServer.serveClient(peer, using: backend, allowedHosts: ["arisoo.local.example"]) {
        _ = Darwin.close(peer)
      }
      defer { _ = Darwin.close(client) }
      try Data(wire.utf8).withUnsafeBytes { bytes in
        let base = try #require(bytes.baseAddress)
        var sent = 0
        while sent < bytes.count {
          let n = Darwin.send(client, base + sent, bytes.count - sent, 0)
          try #require(n > 0)
          sent += n
        }
      }
      _ = Darwin.shutdown(client, SHUT_WR)
      var data = Data()
      var buf = [UInt8](repeating: 0, count: 8192)
      while true {
        let n = Darwin.recv(client, &buf, buf.count, 0)
        if n <= 0 { break }
        data.append(contentsOf: buf.prefix(n))
      }
      return try Reply(data)
    }

    // Proxied request starts locked (only non-private collection visible)
    let lockedReply = try roundTrip(
      "GET /api/memory HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 203.0.113.7\r\n\r\n"
    )
    let lockedJSON = try lockedReply.json().objectValue
    #expect(lockedJSON?["unlocked"] == .bool(false))
    #expect(lockedJSON?["lockedCollections"] == .array([.string("secret")]))
    // Direct collection request to locked private collection fails closed (403)
    let deniedReply = try roundTrip(
      "GET /api/memory?collection=secret HTTP/1.1\r\nHost: arisoo.local.example\r\nX-Forwarded-For: 203.0.113.7\r\n\r\n"
    )
    #expect(deniedReply.status == 403)

    // Bad unlock token rejected
    let badBody = #"{"token":"wrong"}"#
    let badUnlock = try roundTrip(
      "POST /api/memory/unlock HTTP/1.1\r\nHost: arisoo.local.example\r\n"
        + "X-Forwarded-For: 203.0.113.7\r\nContent-Length: \(badBody.utf8.count)\r\n\r\n" + badBody
    )
    #expect(badUnlock.status == 403)

    // Valid unlock token returns HttpOnly SameSite=Strict cookie
    let okBody = #"{"token":"open-sesame"}"#
    let okUnlock = try roundTrip(
      "POST /api/memory/unlock HTTP/1.1\r\nHost: arisoo.local.example\r\n"
        + "X-Forwarded-For: 203.0.113.7\r\nContent-Length: \(okBody.utf8.count)\r\n\r\n" + okBody
    )
    #expect(okUnlock.status == 200)
    let setCookie = try #require(okUnlock.headers["set-cookie"])
    #expect(setCookie.contains("HttpOnly"))
    #expect(setCookie.contains("SameSite=Strict"))
    let cookiePair = String(setCookie.split(separator: ";").first ?? "")

    // Subsequent proxied request with cookie is unlocked
    let unlockedReply = try roundTrip(
      "GET /api/memory HTTP/1.1\r\nHost: arisoo.local.example\r\n"
        + "X-Forwarded-For: 203.0.113.7\r\nCookie: \(cookiePair)\r\n\r\n"
    )
    let unlockedJSON = try unlockedReply.json().objectValue
    #expect(unlockedJSON?["unlocked"] == .bool(true))
    #expect(unlockedJSON?["lockedCollections"] == .array([]))
  }

  struct ReadEndpoint: Sendable {
    let path: String
    let field: String?
    let expected: JSONValue
  }

  @Test(arguments: [
    ReadEndpoint(path: "health", field: "status", expected: .string("ok")),
    ReadEndpoint(path: "jobs", field: "id", expected: .string("ops/host_metrics")),
    ReadEndpoint(path: "runs", field: "runID", expected: .string("limit-50")),
    ReadEndpoint(path: "runs?limit=7", field: "runID", expected: .string("limit-7")),
    ReadEndpoint(path: "models", field: "name", expected: .string("ops.host_metrics")),
    ReadEndpoint(path: "lineage", field: "nodes", expected: .array([.string("ops.host_metrics")])),
    ReadEndpoint(path: "freshness", field: "isStale", expected: .bool(false)),
    ReadEndpoint(path: "tenants", field: nil, expected: .string("primary")),
  ])
  func readEndpoints(_ endpoint: ReadEndpoint) async throws {
    let reply = try await request("/api/" + endpoint.path)
    let json = try reply.json()
    let item = json.arrayValue?.first ?? json
    let value = endpoint.field.map { item.objectValue?[$0] } ?? item
    #expect(value == endpoint.expected)
    if endpoint.path == "lineage" { #expect(item.objectValue?["edges"] == .array([])) }
  }

  @Test
  func triggersEscapedJobID() async throws {
    let reply = try await request(
      "/api/jobs/ops%2Fhost_metrics/trigger",
      method: "POST",
      extraHeaders: "Origin: http://localhost\r\n"
    )
    let run = try reply.json().objectValue
    #expect(run?["jobID"] == .string("ops/host_metrics"))
    #expect(run?["status"] == .string("succeeded"))
  }

  @Test
  func sqlReturnsCellsAndMetadata() async throws {
    // The UTF-8 body spans multiple receives and its byte count differs from its character count.
    let marker = String(repeating: "물", count: 6_000)
    let body = #"{"sql":"SELECT 42 -- "# + marker + #"","max_rows":7}"#
    let reply = try await request(
      "/api/sql",
      method: "POST",
      extraHeaders: "Content-Type: application/json\r\n",
      body: body
    )
    let table = try reply.json().objectValue
    #expect(table?["columns"] == .array([
      .object(["name": .string("value"), "type": .string("BIGINT")]),
      .object(["name": .string("detail"), "type": .string("VARCHAR")]),
    ]))
    #expect(table?["rows"] == .array([.array([.integer(42), .null])]))
    #expect(table?["returnedRows"] == .integer(1))
    #expect(table?["truncated"] == .bool(false))
    #expect(table?["elapsedMs"] == .number(1.25))
  }

  @Test(arguments: ["example.org", "localhost.example.org", "127.0.0.1:bad", "[::ffff:127.0.0.1]"])
  func rejectsNonLoopbackHost(_ host: String) async throws {
    let reply = try await request("/api/health", host: host)
    #expect(reply.status == 403)
    #expect(try reply.json(status: 403).objectValue?["error"]?.stringValue != nil)
  }

  @Test
  func rejectsCrossOriginTrigger() async throws {
    let reply = try await request(
      "/api/jobs/ops%2Fhost_metrics/trigger",
      method: "POST",
      extraHeaders: "Origin: https://example.org\r\n"
    )
    #expect(reply.status == 403)
  }

  @Test
  func returnsJSONErrors() async throws {
    let missing = try await request("/api/missing")
    #expect(try missing.json(status: 404).objectValue?["error"] != nil)
    let wrongMethod = try await request("/api/sql")
    #expect(try wrongMethod.json(status: 405).objectValue?["error"] != nil)
    #expect(wrongMethod.headers["allow"] == "POST")
    let badLimit = try await request("/api/runs?limit=-1")
    #expect(try badLimit.json(status: 400).objectValue?["error"] != nil)
    let invalidSQL = try await request("/api/sql", method: "POST", body: #"{"sql":""}"#)
    #expect(try invalidSQL.json(status: 400).objectValue?["error"] != nil)
    let forbiddenSQL = try await request("/api/sql", method: "POST", body: #"{"sql":"UPDATE x"}"#)
    #expect(try forbiddenSQL.json(status: 403).objectValue?["error"] != nil)
    let backendFailure = try await request("/api/runs?limit=13")
    #expect(try backendFailure.json(status: 500).objectValue?["error"] != nil)
  }

  @Test
  func explainEndpointValidatesReadOnlyAndReturnsPlan() async throws {
    let forbidden = try await request(
      "/api/sql/explain", method: "POST", body: #"{"sql":"DROP TABLE x"}"#
    )
    #expect(try forbidden.json(status: 403).objectValue?["error"] != nil)
    let ok = try await request(
      "/api/sql/explain", method: "POST", body: #"{"sql":"SELECT 1","analyze":false}"#
    )
    let payload = try ok.json(status: 200).objectValue
    #expect(payload?["mode"] == .string("explain"))
  }

  @Test(arguments: [
    "Content-Length: 8\r\n\r\n{}",
    "Content-Length: -1\r\n\r\n",
    "Content-Length: 0\r\nContent-Length: 0\r\n\r\n",
    "Transfer-Encoding: chunked\r\n\r\n",
  ])
  func rejectsInvalidBodyFraming(_ framing: String) async throws {
    let reply = try await exchange("POST /api/sql HTTP/1.1\r\nHost: localhost\r\n" + framing)
    #expect(try reply.json(status: 400).objectValue?["error"] != nil)
  }

  @Test(arguments: ["0.0.0.0", "::", "localhost", "127.0.0.2"])
  func refusesNonLiteralLoopbackBind(_ address: String) {
    let server = ArisooWebServer(backend: MockWebBackend(), bindAddress: address, port: 0)
    let expected = ArisooError.securityViolation("Web UI must bind to 127.0.0.1 or ::1.")
    #expect(throws: expected) { try server.start() }
    #expect(server.boundPort == nil)
  }

  @Test(
    .enabled(if: !useSocketPair, "This environment disallows TCP loopback binds."),
    arguments: ["127.0.0.1", "::1"]
  )
  func bindsEphemeralPortAndStops(_ address: String) async throws {
    let server = ArisooWebServer(backend: MockWebBackend(), bindAddress: address, port: 0)
    defer { server.stop() }
    var callbackPort: UInt16?
    let port = try server.start { callbackPort = $0 }
    #expect(port != 0)
    #expect(server.boundPort == port)
    #expect(callbackPort == port)

    let host = address == "::1" ? "[::1]" : address
    let url = try #require(URL(string: "http://\(host):\(port)/api/health"))
    var request = URLRequest(url: url, timeoutInterval: 5)
    request.cachePolicy = .reloadIgnoringLocalCacheData
    let (body, response) = try await URLSession.shared.data(for: request)
    #expect((response as? HTTPURLResponse)?.statusCode == 200)
    #expect(try JSONValue.parse(data: body).objectValue?["status"] == .string("ok"))
    server.stop()
    #expect(server.boundPort == nil)
  }

  private func request(
    _ path: String,
    method: String = "GET",
    host: String = "localhost",
    extraHeaders: String = "",
    body: String? = nil
  ) async throws -> Reply {
    var wire = "\(method) \(path) HTTP/1.1\r\nHost: \(host)\r\n" + extraHeaders
    if let body { wire += "Content-Length: \(body.utf8.count)\r\n" }
    return try await exchange(wire + "\r\n" + (body ?? ""))
  }

  private func exchange(_ wire: String) async throws -> Reply {
    try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .utility).async {
        continuation.resume(with: Result { try Self.roundTrip(wire) })
      }
    }
  }

  private static func roundTrip(_ wire: String) throws -> Reply {
    let backend = MockWebBackend()
    let server = ArisooWebServer(backend: backend, port: 0)
    defer { server.stop() }
    let descriptor: Int32
    if useSocketPair {
      var pair = [Int32](repeating: -1, count: 2)
      try #require(Darwin.socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
      descriptor = pair[0]
      let peer = pair[1]
      ArisooWebServer.serveClient(peer, using: backend) { _ = Darwin.close(peer) }
    } else {
      descriptor = try connect(to: server.start())
    }
    defer { _ = Darwin.close(descriptor) }

    var noSignal: Int32 = 1
    let optionSize = socklen_t(MemoryLayout<Int32>.size)
    try #require(setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, optionSize) == 0)
    var timeout = timeval(tv_sec: 5, tv_usec: 0)
    let timeoutLength = socklen_t(MemoryLayout<timeval>.size)
    try #require(setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, timeoutLength) == 0)

    try Data(wire.utf8).withUnsafeBytes { bytes in
      let base = try #require(bytes.baseAddress)
      var sent = 0
      while sent < bytes.count {
        let count = Darwin.send(descriptor, base + sent, bytes.count - sent, 0)
        try #require(count > 0)
        sent += count
      }
    }
    _ = Darwin.shutdown(descriptor, SHUT_WR)
    var response = Data()
    var buffer = [UInt8](repeating: 0, count: 8192)
    while true {
      let count = Darwin.recv(descriptor, &buffer, buffer.count, 0)
      try #require(count >= 0)
      if count == 0 { break }
      response.append(contentsOf: buffer.prefix(count))
    }
    return try Reply(response)
  }

  private static func connect(to port: UInt16) throws -> Int32 {
    let descriptor = Darwin.socket(AF_INET, SOCK_STREAM, 0)
    try #require(descriptor >= 0)
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr = in_addr(s_addr: in_addr_t(INADDR_LOOPBACK).bigEndian)
    address.sin_port = port.bigEndian
    let result = withUnsafePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    if result != 0 { _ = Darwin.close(descriptor) }
    try #require(result == 0)
    return descriptor
  }
}

private struct Reply: Sendable {
  let status: Int
  let headers: [String: String]
  let body: Data

  init(_ response: Data) throws {
    let separator = try #require(response.range(of: Data("\r\n\r\n".utf8)))
    let head = String(decoding: response[..<separator.lowerBound], as: UTF8.self)
    let lines = head.components(separatedBy: "\r\n")
    status = try #require(lines[0].split(separator: " ").dropFirst().first.flatMap { Int($0) })
    var headers: [String: String] = [:]
    for line in lines.dropFirst() {
      let fields = line.split(separator: ":", maxSplits: 1)
      try #require(fields.count == 2)
      headers[fields[0].lowercased()] = fields[1].trimmingCharacters(in: .whitespaces)
    }
    self.headers = headers
    body = response[separator.upperBound...]
    if !body.isEmpty {
      #expect(headers["content-length"] == String(body.count))
    }
  }

  func json(status expectedStatus: Int = 200) throws -> JSONValue {
    try #require(status == expectedStatus)
    #expect(headers["content-type"] == "application/json; charset=utf-8")
    return try JSONValue.parse(data: body)
  }
}

private struct GatedMemoryWebBackend: ArisooWebBackend, QueryExecutor {
  let projectName = "Gated Memory Test"
  var executor: any QueryExecutor { self }
  let store: FileMemoryStore
  var memoryStore: (any MemoryStoreProvider)? { store }
  var privateMemoryCollections: [String] { ["secret"] }
  func verifyMemoryUnlockToken(_ token: String) async -> Bool { token == "open-sesame" }
  func memorySessionSigningKey() async -> Data? { Data("unit-test-hmac-key-material-32b!".utf8) }
  func health() async -> JSONValue { .object(["status": .string("ok")]) }
  func listJobs() async -> [JobSpec] { [] }
  func recentRuns(limit: Int) async throws -> [JobRunRecord] { [] }
  func triggerJob(id: String) async throws -> JobRunRecord { throw ArisooError.notFound(id) }
  func listModels() async -> [ModelSpec] { [] }
  func lineageGraph() async -> JSONValue { .object(["nodes": .array([]), "edges": .array([])]) }
  func freshness() async throws -> [FreshnessStatus] { [] }
  func listTenants() async -> [String] { [] }
  func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable {
    QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
  }
  func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
    QueryTable(columns: [], rows: [], truncated: false, elapsedMs: 0)
  }
  func execute(_ sql: String, timeoutSeconds: Double) async throws {}
}

private struct MockWebBackend: ArisooWebBackend, QueryExecutor {
  let projectName = "Arisoo <local> & ops"
  var executor: any QueryExecutor { self }
  private let job = JobSpec(id: "ops/host_metrics", kind: .swift, command: "collect")

  func health() async -> JSONValue { .object(["status": .string("ok")]) }
  func listJobs() async -> [JobSpec] { [job] }

  func recentRuns(limit: Int) async throws -> [JobRunRecord] {
    if limit == 13 { throw ArisooError.databaseError("Fixture failure.") }
    return [run(id: "limit-\(limit)")]
  }

  func triggerJob(id: String) async throws -> JobRunRecord {
    guard id == job.id else { throw ArisooError.notFound(id) }
    return run(id: "triggered")
  }

  func listModels() async -> [ModelSpec] { [ModelSpec(name: "ops.host_metrics", kind: .view)] }

  func lineageGraph() async -> JSONValue {
    .object(["nodes": .array([.string("ops.host_metrics")]), "edges": .array([])])
  }

  func freshness() async throws -> [FreshnessStatus] {
    [
      FreshnessStatus(
        model: "ops.host_metrics", latestTimestamp: "2026-12-21T19:00:00Z",
        ageMinutes: 5, maxAgeMinutes: 30, isStale: false
      )
    ]
  }

  func listTenants() async -> [String] { ["primary", "secondary"] }

  func runReadOnlySQL(_ sql: String, maxRows: Int) async throws -> QueryTable {
    guard sql.hasPrefix("SELECT 42") else { throw ArisooError.securityViolation("Read-only.") }
    guard maxRows == 7, sql.hasSuffix("물") else {
      throw ArisooError.invalidData("Bad query input.")
    }
    return QueryTable(
      columns: [
        ColumnMeta(name: "value", type: "BIGINT"),
        ColumnMeta(name: "detail", type: "VARCHAR"),
      ],
      rows: [[.int64(42), .null]],
      truncated: false,
      elapsedMs: 1.25
    )
  }

  func explainSQL(_ sql: String, analyze: Bool) async throws -> JSONValue {
    guard sql.uppercased().hasPrefix("SELECT") else {
      throw ArisooError.securityViolation("Read-only.")
    }
    return .object([
      "mode": .string(analyze ? "analyze" : "explain"),
      "elapsedMs": .number(0.5),
      "plan": .array([]),
    ])
  }

  func query(_ sql: String, budget: QueryBudget) async throws -> QueryTable {
    throw ArisooError.executionFailed("Use runReadOnlySQL for Web queries.")
  }

  func execute(_ sql: String, timeoutSeconds: Double) async throws {
    throw ArisooError.securityViolation("Read-only.")
  }

  private func run(id: String) -> JobRunRecord {
    JobRunRecord(
      runID: id, jobID: job.id, pool: job.pool, trigger: "manual", status: .succeeded,
      startedAt: Date(timeIntervalSince1970: 0)
    )
  }
}
