import ArisooSQL
import Foundation
import Testing

@Suite("Qdrant Helpers & CLI Parsing v0.5.3")
struct QdrantMemoryStoreTests {
  @Test func cleanDisplayTitleScrubsJSONAndProcessDumps() {
    #expect(QdrantHelpers.cleanDisplayTitle(#"{"key":{"user_id":"u1","data":"x"}}"#) == "")
    #expect(QdrantHelpers.cleanDisplayTitle(#"{"key":{"user_id":"u1""#) == "")
    #expect(QdrantHelpers.cleanDisplayTitle(#"{"title":"Clean Heading","nested":{}}"#) == "Clean Heading")
    #expect(QdrantHelpers.cleanDisplayTitle("USER PID %CPU %MEM VSZ RSS TTY STAT START TIME COMMAND") == "")
    #expect(QdrantHelpers.cleanDisplayTitle("root 1234 0.1 0.2 1000 200 ? S 10:00 0:00 /sbin/launchd") == "")
    #expect(QdrantHelpers.cleanDisplayTitle("[kworker/0:1-events] Actual summary") == "Actual summary")
    #expect(QdrantHelpers.cleanDisplayTitle("### [2026-12-25] Summary: Valid note") == "Valid note")
  }

  @Test func deriveTitleSkipsJSONAndPicksReadableLine() {
    let content = """
      {"key":{"user_id":"u1","opaque":true}}
      [kworker/u8:2]
      Actual human readable title
      """
    #expect(QdrantHelpers.deriveTitle(from: content, fallback: "fallback") == "Actual human readable title")
  }

  @Test func storeReceiptAndReviseArgsNormalizeNodePrefix() {
    let hexID = "a072b81034c70a1b2c3d4e5f60718293a072b81034c70a1b2c3d4e5f60718293"
    let nodeHex = "deadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef"
    let stdout = Data("stored memory id=\(hexID) node_id=node:\(nodeHex)\n".utf8)
    let receipt = QdrantMemoryStore.extractCLIStoreReceipt(from: stdout)
    #expect(receipt.id == hexID)
    #expect(receipt.nodeID == "node:\(nodeHex)")

    // Even when given bare hex, normalizeNodeID & buildCLIReviseArgs ALWAYS emit `node:<hex>`.
    #expect(QdrantMemoryStore.normalizeNodeID(nodeHex) == "node:\(nodeHex)")
    #expect(QdrantMemoryStore.normalizeNodeID("node:\(nodeHex)") == "node:\(nodeHex)")
    let args = QdrantMemoryStore.buildCLIReviseArgs(
      collection: "homelab",
      nodeID: nodeHex,
      expected: hexID,
      content: "Updated body",
      namespace: "homelab/qa-smoke/personal/general",
      requestID: "req-1",
      configPath: nil
    )
    #expect(args.contains("--collection"))
    #expect(args.contains("homelab/qa-smoke/personal/general"))
    #expect(args.contains("--"))
    #expect(args.contains("node:\(nodeHex)"))
    #expect(!args.contains(nodeHex))
  }
}
