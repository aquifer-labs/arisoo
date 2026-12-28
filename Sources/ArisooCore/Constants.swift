import Foundation

/// Shared runtime constants replacing repeated literals across Arisoo targets.
public enum ArisooConstants {
  public static let defaultWebHost = "127.0.0.1"
  public static let defaultWebPort = 8780
  public static let defaultMCPHost = "127.0.0.1"
  public static let defaultMCPPort = 8781
  public static let defaultCacheTTL: TimeInterval = 15
  public static let rememberCookieMaxAgeSeconds = 31_536_000
  public static let sessionCookieMaxAgeSeconds = 86_400

  public static let memorySessionCookieName = "arisoo_mem_session"
  public static let memoryLockedCookieName = "arisoo_mem_locked"
  public static let loopbackHosts: Set<String> = ["localhost", "127.0.0.1", "[::1]"]
  public static let proxyHeaders: [String] = [
    "x-forwarded-for", "forwarded", "x-real-ip", "x-forwarded-host", "x-forwarded-proto",
  ]
}

/// Canonical REST API route paths served by `ArisooWebServer`.
public enum WebRoute {
  public static let memory = "/api/memory"
  public static let memoryProviders = "/api/memory/providers"
  public static let memoryStatus = "/api/memory/status"
  public static let memoryFacets = "/api/memory/facets"
  public static let memoryGraph = "/api/memory/graph"
  public static let memoryCommunities = "/api/memory/communities"
  public static let memoryTelemetry = "/api/memory/telemetry"
  public static let memoryStream = "/api/memory/stream"
  public static let memoryStore = "/api/memory/store"
  public static let memoryRevise = "/api/memory/revise"
  public static let memoryLink = "/api/memory/link"
  public static let memoryRetract = "/api/memory/retract"
  public static let memoryUnlock = "/api/memory/unlock"
  public static let memoryLock = "/api/memory/lock"
  public static let privateSessionSettings = "/api/settings/private-session"
  public static let hostServices = "/api/host/services"
  public static let hostPorts = "/api/host/ports"
  public static let hostDrift = "/api/host/drift"
}

/// Canonical Qdrant payload field names shared by `QdrantMemoryStore` and `WorkItemStore`.
public enum QdrantField {
  public static let id = "id"
  public static let nodeID = "node_id"
  public static let sourceNodeID = "source_node_id"
  public static let entityKind = "entity_kind"
  public static let kind = "kind"
  public static let metadata = "metadata"
  public static let metadataKind = "metadata.kind"
  public static let extV2 = "artesian.v2.ext"
  public static let okfType = "okf_type"
  public static let okfTier = "okf_tier"
  public static let namespacePath = "namespace_path"
  public static let project = "project"
  public static let state = "state"
  public static let archived = "archived"
  public static let title = "title"
  public static let content = "content"
  public static let tags = "tags"
  public static let recordKind = "record_kind"
  public static let tier = "tier"
  public static let scope = "scope"
  public static let evidenceRef = "evidence_ref"
  public static let source = "source"
  public static let createdAt = "created_at"
  public static let updatedAt = "updated_at"
  public static let timestamp = "timestamp"
  public static let lastAccess = "last_access"
  public static let accessCount = "access_count"
  public static let supersedesID = "supersedes_id"
  public static let relations = "relations"
  public static let communityID = "community_id"
  public static let communityLevel = "community_level"
  public static let memberCount = "member_count"
  public static let topEntities = "top_entities"
  public static let memberNodeIDs = "member_node_ids"
  public static let communityReportKind = "community_report"
  public static let compatID = "__artesian_compat"
}
