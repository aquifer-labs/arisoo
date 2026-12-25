import ArisooCore
import CryptoKit
import Foundation

/// Project-owned semantic terms, Apache Ossie `0.3.0.dev0` models, and pinned metric queries.
public struct SemanticCatalog: Sendable {
  public static let supportedOssieVersion = "0.3.0.dev0"

  public struct OssieAIContext: Codable, Sendable, Equatable {
    public let instructions: String?
    public let synonyms: [String]?
    public let examples: [String]?
    public let rawText: String?

    public init(
      instructions: String? = nil,
      synonyms: [String]? = nil,
      examples: [String]? = nil,
      rawText: String? = nil
    ) {
      self.instructions = instructions
      self.synonyms = synonyms
      self.examples = examples
      self.rawText = rawText
    }

    /// Parses an Ossie `AIContext` (`string | object`). Strictly advisory; never grants authority.
    static func parse(_ value: JSONValue) throws -> OssieAIContext {
      switch value {
      case .string(let text):
        return OssieAIContext(rawText: text)
      case .object(let obj):
        let instructions: String?
        if let v = obj["instructions"] {
          guard let s = v.stringValue else {
            throw ArisooError.invalidConfig("Ossie ai_context.instructions must be a string.")
          }
          instructions = s
        } else {
          instructions = nil
        }
        let synonyms = try parseStringArray(obj["synonyms"], field: "ai_context.synonyms")
        let examples = try parseStringArray(obj["examples"], field: "ai_context.examples")
        return OssieAIContext(instructions: instructions, synonyms: synonyms, examples: examples)
      default:
        throw ArisooError.invalidConfig("Ossie ai_context must be a string or object.")
      }
    }

    private static func parseStringArray(_ value: JSONValue?, field: String) throws -> [String]? {
      guard let value else { return nil }
      guard let arr = value.arrayValue else {
        throw ArisooError.invalidConfig("Ossie \(field) must be an array of strings.")
      }
      return try arr.map {
        guard let s = $0.stringValue else {
          throw ArisooError.invalidConfig("Ossie \(field) items must be strings.")
        }
        return s
      }
    }
  }

  public struct OssieDialectExpression: Codable, Sendable, Equatable {
    public let dialect: String
    public let expression: String

    public init(dialect: String, expression: String) {
      self.dialect = dialect
      self.expression = expression
    }
  }

  public struct OssieExpression: Codable, Sendable, Equatable {
    public let sql: String?
    public let nonportableDialects: [OssieDialectExpression]?

    enum CodingKeys: String, CodingKey {
      case sql
      case nonportableDialects = "nonportable_dialects"
    }

    public init(sql: String? = nil, nonportableDialects: [OssieDialectExpression]? = nil) {
      self.sql = sql
      self.nonportableDialects = nonportableDialects
    }
  }

  public struct OssieSource: Codable, Sendable, Equatable {
    public let name: String?
    public let kind: String?
    public let identifier: [String]?

    public init(name: String? = nil, kind: String? = nil, identifier: [String]? = nil) {
      self.name = name
      self.kind = kind
      self.identifier = identifier
    }

    public var qualifiedTableName: String? {
      if let identifier, !identifier.isEmpty {
        return identifier.joined(separator: ".")
      }
      if let name, !name.isEmpty {
        return name
      }
      return nil
    }
  }

  public struct OssieExtension: Codable, Sendable, Equatable {
    public let vendorName: String
    public let data: [String: JSONValue]

    enum CodingKeys: String, CodingKey {
      case vendorName = "vendor_name"
      case data
    }

    public init(vendorName: String, data: [String: JSONValue]) {
      self.vendorName = vendorName
      self.data = data
    }
  }

  public struct OssieField: Codable, Sendable, Equatable {
    public let name: String
    public let expression: OssieExpression
    public let label: String?
    public let displayName: String?
    public let description: String?
    public let datatype: String?
    public let isTime: Bool?
    public let aiContext: OssieAIContext?

    enum CodingKeys: String, CodingKey {
      case name, expression, label, description, datatype
      case displayName = "display_name"
      case isTime = "is_time"
      case aiContext = "ai_context"
    }

    public init(
      name: String, expression: OssieExpression, label: String? = nil,
      displayName: String? = nil, description: String? = nil, datatype: String? = nil,
      isTime: Bool? = nil, aiContext: OssieAIContext? = nil
    ) {
      self.name = name
      self.expression = expression
      self.label = label
      self.displayName = displayName
      self.description = description
      self.datatype = datatype
      self.isTime = isTime
      self.aiContext = aiContext
    }
  }

  public struct OssieMetric: Codable, Sendable, Equatable {
    public let name: String
    public let expression: OssieExpression
    public let displayName: String?
    public let description: String?
    public let datatype: String?
    public let aiContext: OssieAIContext?

    enum CodingKeys: String, CodingKey {
      case name, expression, description, datatype
      case displayName = "display_name"
      case aiContext = "ai_context"
    }

    public init(
      name: String, expression: OssieExpression, displayName: String? = nil,
      description: String? = nil, datatype: String? = nil, aiContext: OssieAIContext? = nil
    ) {
      self.name = name
      self.expression = expression
      self.displayName = displayName
      self.description = description
      self.datatype = datatype
      self.aiContext = aiContext
    }
  }

  public struct OssieDataset: Codable, Sendable, Equatable {
    public let name: String
    public let source: OssieSource
    public let primaryKey: [String]?
    public let uniqueKeys: [[String]]?
    public let description: String?
    public let aiContext: OssieAIContext?
    public let fields: [OssieField]
    public let metrics: [OssieMetric]
    public let nonportableExtensions: [OssieExtension]

    enum CodingKeys: String, CodingKey {
      case name, source, description, fields, metrics
      case primaryKey = "primary_key"
      case uniqueKeys = "unique_keys"
      case aiContext = "ai_context"
      case nonportableExtensions = "nonportable_extensions"
    }

    public init(
      name: String, source: OssieSource, primaryKey: [String]? = nil,
      uniqueKeys: [[String]]? = nil, description: String? = nil,
      aiContext: OssieAIContext? = nil, fields: [OssieField] = [],
      metrics: [OssieMetric] = [], nonportableExtensions: [OssieExtension] = []
    ) {
      self.name = name
      self.source = source
      self.primaryKey = primaryKey
      self.uniqueKeys = uniqueKeys
      self.description = description
      self.aiContext = aiContext
      self.fields = fields
      self.metrics = metrics
      self.nonportableExtensions = nonportableExtensions
    }
  }

  public struct OssieRelationship: Codable, Sendable, Equatable {
    public enum Cardinality: String, Codable, Sendable {
      case manyToOne = "ManyToOne"
      case oneToOne = "OneToOne"
      case oneToMany = "OneToMany"
    }

    public let name: String
    public let from: String
    public let to: String
    public let fromColumns: [String]
    public let toColumns: [String]
    public let cardinality: Cardinality
    public let aiContext: OssieAIContext?

    enum CodingKeys: String, CodingKey {
      case name, from, to, cardinality
      case fromColumns = "from_columns"
      case toColumns = "to_columns"
      case aiContext = "ai_context"
    }

    public init(
      name: String, from: String, to: String, fromColumns: [String], toColumns: [String],
      cardinality: Cardinality = .manyToOne, aiContext: OssieAIContext? = nil
    ) {
      self.name = name
      self.from = from
      self.to = to
      self.fromColumns = fromColumns
      self.toColumns = toColumns
      self.cardinality = cardinality
      self.aiContext = aiContext
    }
  }

  public struct OssieModel: Codable, Sendable, Equatable {
    public let version: String
    public let name: String
    public let description: String?
    public let aiContext: OssieAIContext?
    public let datasets: [OssieDataset]
    public let relationships: [OssieRelationship]
    public let metrics: [OssieMetric]
    public let nonportableExtensions: [OssieExtension]

    enum CodingKeys: String, CodingKey {
      case version, name, description, datasets, relationships, metrics
      case aiContext = "ai_context"
      case nonportableExtensions = "nonportable_extensions"
    }

    public func arisooExtensionData() throws -> [String: JSONValue]? {
      let matches = nonportableExtensions.filter { $0.vendorName == "arisoo" }
      guard matches.count <= 1 else {
        throw ArisooError.invalidConfig("Ossie model '\(name)' contains duplicate 'arisoo' extensions.")
      }
      return matches.first?.data
    }
  }

  public struct Entry: Codable, Sendable, Equatable {
    public enum Classification: String, Codable, Sendable {
      case `public`, internalUse = "internal", nda, restricted
    }

    public let id: String
    public let title: String
    public let description: String
    public let tenant: String
    public let domain: String
    public let classification: Classification
    public let sqlFile: String?
    public let sqlSHA256: String?
    public let parameters: [String]?
    public let model: String?
    public let freshnessSLAMinutes: Int?
    public let ossieVersion: String?
    public let ossieModelName: String?
    public let datasets: [OssieDataset]?
    public let relationships: [OssieRelationship]?
    public let metrics: [OssieMetric]?
    public let aiContext: OssieAIContext?
    public let sourceFormat: String?

    enum CodingKeys: String, CodingKey {
      case id, title, description, tenant, domain, classification, parameters, model
      case datasets, relationships, metrics
      case sqlFile = "sql_file"
      case sqlSHA256 = "sql_sha256"
      case freshnessSLAMinutes = "freshness_sla_minutes"
      case ossieVersion = "ossie_version"
      case ossieModelName = "ossie_model_name"
      case aiContext = "ai_context"
      case sourceFormat = "source_format"
    }

    public init(
      id: String, title: String, description: String, tenant: String, domain: String,
      classification: Classification, sqlFile: String? = nil, sqlSHA256: String? = nil,
      parameters: [String]? = nil, model: String? = nil, freshnessSLAMinutes: Int? = nil,
      ossieVersion: String? = nil, ossieModelName: String? = nil,
      datasets: [OssieDataset]? = nil, relationships: [OssieRelationship]? = nil,
      metrics: [OssieMetric]? = nil, aiContext: OssieAIContext? = nil,
      sourceFormat: String? = nil
    ) {
      self.id = id
      self.title = title
      self.description = description
      self.tenant = tenant
      self.domain = domain
      self.classification = classification
      self.sqlFile = sqlFile
      self.sqlSHA256 = sqlSHA256
      self.parameters = parameters
      self.model = model
      self.freshnessSLAMinutes = freshnessSLAMinutes
      self.ossieVersion = ossieVersion
      self.ossieModelName = ossieModelName
      self.datasets = datasets
      self.relationships = relationships
      self.metrics = metrics
      self.aiContext = aiContext
      self.sourceFormat = sourceFormat
    }

    /// Backing `schema.table` (or `catalog.schema.table`) from explicit `model`, Ossie dataset source, or `Model: ...` doc note.
    public var targetModel: String? {
      if let explicit = model?.trimmingCharacters(in: .whitespacesAndNewlines), !explicit.isEmpty {
        return explicit
      }
      if let firstSource = datasets?.first?.source.qualifiedTableName {
        return firstSource
      }
      let pattern = #/\bModel:\s*([A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*){1,2})/#
      return description.firstMatch(of: pattern).map { String($0.output.1) }
    }

    /// Emits a valid catalog-qualified preview query for Workbench.
    public func previewSQL(catalogAlias: String, limit: Int = 100) -> String? {
      guard let target = targetModel else { return nil }
      let parts = target.split(separator: ".").map(String.init)
      let qualifiedParts: [String]
      if parts.count == 3 {
        qualifiedParts = parts
      } else if parts.count == 2 {
        qualifiedParts = [catalogAlias] + parts
      } else {
        return nil
      }
      let rendered = qualifiedParts.map(Self.formatIdentifier).joined(separator: ".")
      return "SELECT * FROM \(rendered) LIMIT \(max(1, limit));"
    }

    private static func formatIdentifier(_ name: String) -> String {
      if name.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_]*/) != nil {
        return name
      }
      return "\"\(name.replacing("\"", with: "\"\""))\""
    }
  }

  private let directory: URL
  public let entries: [Entry]
  public let ossieModels: [OssieModel]

  private static let ossieKeys: Set<String> = [
    "version", "datasets", "relationships", "metrics", "nonportable_extensions", "ai_context",
  ]
  private static let legacyKeys: Set<String> = [
    "id", "title", "tenant", "domain", "classification", "sql_file", "sql_sha256", "parameters", "model",
  ]
  private static let allowedTopLevelOssieKeys: Set<String> = [
    "version", "name", "description", "ai_context", "datasets", "relationships", "metrics",
    "nonportable_extensions",
  ]
  private static let allowedDataTypes: Set<String> = [
    "String", "Integer", "Decimal", "Float", "Boolean", "Date", "Time", "DateTime", "DateTimeTz", "Opaque",
  ]

  public init(directory: URL) throws {
    self.directory = directory.resolvingSymlinksInPath()
    guard FileManager.default.fileExists(atPath: directory.path) else {
      entries = []
      ossieModels = []
      return
    }
    let urls = try FileManager.default.contentsOfDirectory(
      at: self.directory, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey],
      options: [.skipsHiddenFiles])
    var terms: [Entry] = []
    var models: [OssieModel] = []
    var modelNames = Set<String>()
    var identities = Set<[String]>()
    for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
      let ext = url.pathExtension.lowercased()
      guard ["json", "yaml", "yml"].contains(ext) else { continue }
      let attributes = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
      let resolved = url.resolvingSymlinksInPath()
      guard attributes.isSymbolicLink != true,
        resolved.path.hasPrefix(self.directory.path + "/"),
        attributes.isRegularFile == true,
        let size = attributes.fileSize, size <= 1024 * 1024
      else { throw ArisooError.invalidConfig("Invalid semantic manifest file.") }
      let data = try Data(contentsOf: url)
      let rawValue: JSONValue
      if ext == "json" {
        rawValue = try JSONValue.parse(data: data)
      } else if let text = String(data: data, encoding: .utf8),
        let first = text.trimmingCharacters(in: .whitespacesAndNewlines).first,
        first == "{" || first == "[",
        let decoded = try? JSONDecoder().decode(JSONValue.self, from: data)
      {
        rawValue = decoded
      } else {
        rawValue = try SafeYAMLParser.parse(data: data)
      }
      let (parsedEntries, parsedModels) = try Self.decodeManifest(rawValue)
      for model in parsedModels {
        guard modelNames.insert(model.name).inserted else {
          throw ArisooError.invalidConfig("Duplicate Ossie semantic model name '\(model.name)'.")
        }
        models.append(model)
      }
      for term in parsedEntries {
        guard TenantScope.isValidIdentifier(term.tenant), TenantScope.isValidIdentifier(term.domain),
          term.id.wholeMatch(of: /[a-z][a-z0-9_.-]{0,127}/) != nil,
          !term.title.isEmpty, term.title.utf8.count <= 256, term.description.utf8.count <= 4096,
          identities.insert([term.tenant, term.domain, term.id]).inserted
        else { throw ArisooError.invalidConfig("Invalid or duplicate semantic entry.") }
        terms.append(term)
      }
    }
    entries = terms.sorted { ($0.id, $0.tenant, $0.domain) < ($1.id, $1.tenant, $1.domain) }
    ossieModels = models.sorted { $0.name < $1.name }
  }

  public func model(named name: String) -> OssieModel? {
    ossieModels.first { $0.name == name }
  }

  /// Validates a parsed JSON/YAML document against the Apache Ossie `0.3.0.dev0` core schema.
  public static func validateOssieDocument(_ value: JSONValue) throws -> OssieModel {
    guard let obj = value.objectValue else {
      throw ArisooError.invalidConfig("Ossie semantic model must be an object.")
    }
    let unknown = Set(obj.keys).subtracting(allowedTopLevelOssieKeys)
    guard unknown.isEmpty else {
      throw ArisooError.invalidConfig(
        "Ossie semantic model contains unexpected keys: \(unknown.sorted().joined(separator: ", "))."
      )
    }
    guard let version = obj["version"]?.stringValue, version == supportedOssieVersion else {
      throw ArisooError.invalidConfig("Unsupported Ossie version; expected '\(supportedOssieVersion)'.")
    }
    guard let name = obj["name"]?.stringValue, !name.trimmingCharacters(in: .whitespaces).isEmpty else {
      throw ArisooError.invalidConfig("Ossie semantic model requires a non-empty 'name'.")
    }
    let description = try optionalString(obj["description"], field: "description")
    let aiContext = try obj["ai_context"].map(OssieAIContext.parse)
    let extensions = try parseExtensions(obj["nonportable_extensions"])

    guard let rawDatasets = obj["datasets"]?.arrayValue, !rawDatasets.isEmpty else {
      throw ArisooError.invalidConfig("Ossie semantic model requires a non-empty 'datasets' array.")
    }
    var datasets: [OssieDataset] = []
    var datasetNames = Set<String>()
    for item in rawDatasets {
      let ds = try parseDataset(item)
      guard datasetNames.insert(ds.name).inserted else {
        throw ArisooError.invalidConfig("Duplicate Ossie dataset '\(ds.name)'.")
      }
      datasets.append(ds)
    }

    var relationships: [OssieRelationship] = []
    var relNames = Set<String>()
    if let rawRels = obj["relationships"] {
      guard let arr = rawRels.arrayValue else {
        throw ArisooError.invalidConfig("Ossie 'relationships' must be an array.")
      }
      for item in arr {
        let rel = try parseRelationship(item)
        guard relNames.insert(rel.name).inserted else {
          throw ArisooError.invalidConfig("Duplicate Ossie relationship '\(rel.name)'.")
        }
        guard datasetNames.contains(rel.from), datasetNames.contains(rel.to) else {
          throw ArisooError.invalidConfig(
            "Ossie relationship '\(rel.name)' references unknown dataset '\(rel.from)' -> '\(rel.to)'."
          )
        }
        relationships.append(rel)
      }
    }

    var metrics: [OssieMetric] = []
    var metricNames = Set<String>()
    if let rawMetrics = obj["metrics"] {
      guard let arr = rawMetrics.arrayValue else {
        throw ArisooError.invalidConfig("Ossie 'metrics' must be an array.")
      }
      for item in arr {
        let m = try parseMetric(item)
        guard metricNames.insert(m.name).inserted else {
          throw ArisooError.invalidConfig("Duplicate Ossie model metric '\(m.name)'.")
        }
        metrics.append(m)
      }
    }

    return OssieModel(
      version: version, name: name, description: description, aiContext: aiContext,
      datasets: datasets, relationships: relationships, metrics: metrics,
      nonportableExtensions: extensions)
  }

  private static func decodeManifest(_ value: JSONValue) throws -> ([Entry], [OssieModel]) {
    if let array = value.arrayValue {
      var entries: [Entry] = []
      for item in array {
        guard let obj = item.objectValue else {
          throw ArisooError.invalidConfig("Legacy semantic array elements must be objects.")
        }
        if !Set(obj.keys).intersection(ossieKeys).isEmpty {
          throw ArisooError.invalidConfig("Ambiguous manifest: Ossie keys are not permitted inside legacy array.")
        }
        entries.append(try decodeLegacyEntry(item))
      }
      return (entries, [])
    }
    guard let obj = value.objectValue else {
      throw ArisooError.invalidConfig("Semantic manifest must be a JSON/YAML object or legacy array.")
    }
    let keys = Set(obj.keys)
    let hasOssie = !keys.intersection(ossieKeys).isEmpty
    let hasLegacy = !keys.intersection(legacyKeys).isEmpty
    if hasOssie && hasLegacy {
      throw ArisooError.invalidConfig(
        "Ambiguous semantic manifest mixes Apache Ossie and legacy flat JSON fields."
      )
    }
    if hasOssie {
      let model = try validateOssieDocument(value)
      let entry = try normalizeOssieModel(model)
      return ([entry], [model])
    }
    return ([try decodeLegacyEntry(value)], [])
  }

  private static func decodeLegacyEntry(_ value: JSONValue) throws -> Entry {
    let data = try value.encoded()
    let decoded = try JSONDecoder().decode(Entry.self, from: data)
    return Entry(
      id: decoded.id, title: decoded.title, description: decoded.description,
      tenant: decoded.tenant, domain: decoded.domain, classification: decoded.classification,
      sqlFile: decoded.sqlFile, sqlSHA256: decoded.sqlSHA256, parameters: decoded.parameters,
      model: decoded.model, freshnessSLAMinutes: decoded.freshnessSLAMinutes,
      ossieVersion: nil, ossieModelName: nil, datasets: nil, relationships: nil, metrics: nil,
      aiContext: nil, sourceFormat: "legacy_json")
  }

  /// Normalizes an Ossie model into Arisoo's unified `Entry`. Requires explicit `arisoo` extension
  /// carrying `tenant`, `domain`, and `classification` (fail-closed — `ai_context` never grants authority).
  private static func normalizeOssieModel(_ model: OssieModel) throws -> Entry {
    guard let ext = try model.arisooExtensionData() else {
      throw ArisooError.invalidConfig(
        "Ossie model '\(model.name)' requires a 'nonportable_extensions' entry with vendor_name 'arisoo'."
      )
    }
    guard let tenant = ext["tenant"]?.stringValue, TenantScope.isValidIdentifier(tenant),
      let domain = ext["domain"]?.stringValue, TenantScope.isValidIdentifier(domain),
      let classRaw = ext["classification"]?.stringValue,
      let classification = Entry.Classification(rawValue: classRaw)
    else {
      throw ArisooError.invalidConfig(
        "Ossie 'arisoo' extension requires valid tenant, domain, and classification."
      )
    }
    let id: String
    if let explicitID = ext["id"]?.stringValue, !explicitID.isEmpty {
      id = explicitID
    } else {
      id = sanitizeOssieIdentifier(model.name)
    }
    let title = ext["title"]?.stringValue ?? model.name
    let description = model.description ?? ext["description"]?.stringValue ?? ""
    let sqlFile = ext["sql_file"]?.stringValue
    let sqlSHA256 = ext["sql_sha256"]?.stringValue
    let parameters: [String]?
    if let rawParams = ext["parameters"] {
      guard let arr = rawParams.arrayValue else {
        throw ArisooError.invalidConfig("Ossie arisoo.parameters must be an array of strings.")
      }
      parameters = try arr.map {
        guard let s = $0.stringValue else {
          throw ArisooError.invalidConfig("Ossie arisoo.parameters items must be strings.")
        }
        return s
      }
    } else {
      parameters = nil
    }
    let freshnessSLA: Int?
    if let rawSLA = ext["freshness_sla_minutes"] {
      guard let value = rawSLA.intValue, value > 0 else {
        throw ArisooError.invalidConfig("Ossie arisoo.freshness_sla_minutes must be a positive integer.")
      }
      freshnessSLA = value
    } else {
      freshnessSLA = nil
    }
    let modelRef = ext["model"]?.stringValue ?? model.datasets.first?.source.qualifiedTableName
    return Entry(
      id: id, title: title, description: description, tenant: tenant, domain: domain,
      classification: classification, sqlFile: sqlFile, sqlSHA256: sqlSHA256,
      parameters: parameters, model: modelRef, freshnessSLAMinutes: freshnessSLA,
      ossieVersion: model.version, ossieModelName: model.name,
      datasets: model.datasets, relationships: model.relationships, metrics: model.metrics,
      aiContext: model.aiContext, sourceFormat: "ossie")
  }

  private static func sanitizeOssieIdentifier(_ name: String) -> String {
    let lowered = name.lowercased()
    var out = ""
    for ch in lowered {
      if ("a"..."z").contains(ch) || ("0"..."9").contains(ch) || ch == "_" || ch == "." || ch == "-" {
        out.append(ch)
      } else {
        out.append("_")
      }
    }
    if out.isEmpty || !(("a"..."z").contains(out.first!)) {
      out = "m_" + out
    }
    return String(out.prefix(128))
  }

  private static func parseExtensions(_ value: JSONValue?) throws -> [OssieExtension] {
    guard let value else { return [] }
    guard let arr = value.arrayValue else {
      throw ArisooError.invalidConfig("Ossie 'nonportable_extensions' must be an array.")
    }
    return try arr.map { item in
      guard let obj = item.objectValue else {
        throw ArisooError.invalidConfig("Ossie nonportable_extensions entry must be an object.")
      }
      guard Set(obj.keys) == ["vendor_name", "data"],
        let vendor = obj["vendor_name"]?.stringValue, !vendor.isEmpty,
        let data = obj["data"]?.objectValue
      else {
        throw ArisooError.invalidConfig(
          "Ossie nonportable_extensions entry requires strictly 'vendor_name' and object 'data'."
        )
      }
      return OssieExtension(vendorName: vendor, data: data)
    }
  }

  private static func parseExpression(_ value: JSONValue?) throws -> OssieExpression {
    guard let obj = value?.objectValue else {
      throw ArisooError.invalidConfig("Ossie expression must be an object.")
    }
    guard Set(obj.keys).isSubset(of: ["sql", "nonportable_dialects"]) else {
      throw ArisooError.invalidConfig("Ossie expression contains unexpected keys.")
    }
    let sql = try optionalString(obj["sql"], field: "expression.sql")
    if let sql, sql.isEmpty {
      throw ArisooError.invalidConfig("Ossie expression.sql must be non-empty.")
    }
    var dialects: [OssieDialectExpression]?
    if let raw = obj["nonportable_dialects"] {
      guard let arr = raw.arrayValue, !arr.isEmpty else {
        throw ArisooError.invalidConfig("Ossie nonportable_dialects must be a non-empty array.")
      }
      dialects = try arr.map { elem in
        guard let dObj = elem.objectValue,
          Set(dObj.keys) == ["dialect", "expression"],
          let dialect = dObj["dialect"]?.stringValue, !dialect.isEmpty,
          let expr = dObj["expression"]?.stringValue, !expr.isEmpty
        else {
          throw ArisooError.invalidConfig("Invalid Ossie dialect expression.")
        }
        return OssieDialectExpression(dialect: dialect, expression: expr)
      }
    }
    guard sql != nil || dialects != nil else {
      throw ArisooError.invalidConfig("Ossie expression requires 'sql' or 'nonportable_dialects'.")
    }
    return OssieExpression(sql: sql, nonportableDialects: dialects)
  }

  private static func parseSource(_ value: JSONValue?) throws -> OssieSource {
    guard let value else {
      throw ArisooError.invalidConfig("Ossie dataset requires 'source'.")
    }
    if let str = value.stringValue {
      guard !str.isEmpty else {
        throw ArisooError.invalidConfig("Ossie dataset source string must be non-empty.")
      }
      return OssieSource(name: str)
    }
    guard let obj = value.objectValue,
      Set(obj.keys) == ["kind", "identifier"],
      obj["kind"]?.stringValue == "table",
      let idArr = obj["identifier"]?.arrayValue, !idArr.isEmpty
    else {
      throw ArisooError.invalidConfig("Invalid Ossie dataset table source.")
    }
    let parts = try idArr.map { part -> String in
      guard let s = part.stringValue, !s.isEmpty else {
        throw ArisooError.invalidConfig("Ossie table source identifier parts must be non-empty strings.")
      }
      return s
    }
    return OssieSource(kind: "table", identifier: parts)
  }

  private static func parseDataset(_ value: JSONValue) throws -> OssieDataset {
    guard let obj = value.objectValue else {
      throw ArisooError.invalidConfig("Ossie dataset must be an object.")
    }
    let allowed: Set<String> = [
      "name", "source", "primary_key", "unique_keys", "description", "ai_context",
      "fields", "metrics", "nonportable_extensions",
    ]
    guard Set(obj.keys).isSubset(of: allowed) else {
      throw ArisooError.invalidConfig("Ossie dataset contains unexpected keys.")
    }
    guard let name = obj["name"]?.stringValue, !name.isEmpty else {
      throw ArisooError.invalidConfig("Ossie dataset requires a non-empty 'name'.")
    }
    let source = try parseSource(obj["source"])
    let description = try optionalString(obj["description"], field: "dataset.description")
    let aiContext = try obj["ai_context"].map(OssieAIContext.parse)
    let extensions = try parseExtensions(obj["nonportable_extensions"])
    let primaryKey = try parseStringList(obj["primary_key"], field: "dataset.primary_key", unique: true)
    var uniqueKeys: [[String]]?
    if let rawUK = obj["unique_keys"] {
      guard let arr = rawUK.arrayValue, !arr.isEmpty else {
        throw ArisooError.invalidConfig("Ossie dataset.unique_keys must be a non-empty array.")
      }
      uniqueKeys = try arr.map {
        guard let list = try parseStringList($0, field: "dataset.unique_keys[]", unique: true), !list.isEmpty else {
          throw ArisooError.invalidConfig("Ossie dataset.unique_keys entries must be non-empty.")
        }
        return list
      }
    }

    var namespace = Set<String>()
    var fields: [OssieField] = []
    if let rawFields = obj["fields"] {
      guard let arr = rawFields.arrayValue else {
        throw ArisooError.invalidConfig("Ossie dataset.fields must be an array.")
      }
      for item in arr {
        let field = try parseField(item)
        guard namespace.insert(field.name).inserted else {
          throw ArisooError.invalidConfig("Duplicate field/metric name '\(field.name)' in dataset '\(name)'.")
        }
        fields.append(field)
      }
    }
    var metrics: [OssieMetric] = []
    if let rawMetrics = obj["metrics"] {
      guard let arr = rawMetrics.arrayValue else {
        throw ArisooError.invalidConfig("Ossie dataset.metrics must be an array.")
      }
      for item in arr {
        let metric = try parseMetric(item)
        guard namespace.insert(metric.name).inserted else {
          throw ArisooError.invalidConfig("Duplicate field/metric name '\(metric.name)' in dataset '\(name)'.")
        }
        metrics.append(metric)
      }
    }
    return OssieDataset(
      name: name, source: source, primaryKey: primaryKey, uniqueKeys: uniqueKeys,
      description: description, aiContext: aiContext, fields: fields, metrics: metrics,
      nonportableExtensions: extensions)
  }

  private static func parseField(_ value: JSONValue) throws -> OssieField {
    guard let obj = value.objectValue else {
      throw ArisooError.invalidConfig("Ossie field must be an object.")
    }
    let allowed: Set<String> = [
      "name", "expression", "dimension", "label", "display_name", "description",
      "datatype", "ai_context", "extended_metadata", "nonportable_extensions",
    ]
    guard Set(obj.keys).isSubset(of: allowed) else {
      throw ArisooError.invalidConfig("Ossie field contains unexpected keys.")
    }
    guard let name = obj["name"]?.stringValue, !name.isEmpty else {
      throw ArisooError.invalidConfig("Ossie field requires a non-empty 'name'.")
    }
    let expression = try parseExpression(obj["expression"])
    let datatype = try optionalString(obj["datatype"], field: "field.datatype")
    if let datatype, !allowedDataTypes.contains(datatype) {
      throw ArisooError.invalidConfig("Unsupported Ossie datatype '\(datatype)'.")
    }
    var isTime: Bool?
    if let dim = obj["dimension"] {
      guard let dObj = dim.objectValue, Set(dObj.keys).isSubset(of: ["is_time"]) else {
        throw ArisooError.invalidConfig("Invalid Ossie field.dimension object.")
      }
      isTime = dObj["is_time"]?.boolValue
    }
    return OssieField(
      name: name, expression: expression,
      label: try optionalString(obj["label"], field: "field.label"),
      displayName: try optionalString(obj["display_name"], field: "field.display_name"),
      description: try optionalString(obj["description"], field: "field.description"),
      datatype: datatype, isTime: isTime,
      aiContext: try obj["ai_context"].map(OssieAIContext.parse))
  }

  private static func parseMetric(_ value: JSONValue) throws -> OssieMetric {
    guard let obj = value.objectValue else {
      throw ArisooError.invalidConfig("Ossie metric must be an object.")
    }
    let allowed: Set<String> = [
      "name", "expression", "display_name", "description", "datatype",
      "ai_context", "extended_metadata", "nonportable_extensions",
    ]
    guard Set(obj.keys).isSubset(of: allowed) else {
      throw ArisooError.invalidConfig("Ossie metric contains unexpected keys.")
    }
    guard let name = obj["name"]?.stringValue, !name.isEmpty else {
      throw ArisooError.invalidConfig("Ossie metric requires a non-empty 'name'.")
    }
    let expression = try parseExpression(obj["expression"])
    let datatype = try optionalString(obj["datatype"], field: "metric.datatype")
    if let datatype, !allowedDataTypes.contains(datatype) {
      throw ArisooError.invalidConfig("Unsupported Ossie datatype '\(datatype)'.")
    }
    return OssieMetric(
      name: name, expression: expression,
      displayName: try optionalString(obj["display_name"], field: "metric.display_name"),
      description: try optionalString(obj["description"], field: "metric.description"),
      datatype: datatype,
      aiContext: try obj["ai_context"].map(OssieAIContext.parse))
  }

  private static func parseRelationship(_ value: JSONValue) throws -> OssieRelationship {
    guard let obj = value.objectValue else {
      throw ArisooError.invalidConfig("Ossie relationship must be an object.")
    }
    let allowed: Set<String> = [
      "name", "from", "to", "from_columns", "to_columns", "cardinality", "ai_context", "nonportable_extensions",
    ]
    guard Set(obj.keys).isSubset(of: allowed) else {
      throw ArisooError.invalidConfig("Ossie relationship contains unexpected keys.")
    }
    guard let name = obj["name"]?.stringValue, !name.isEmpty,
      let from = obj["from"]?.stringValue, !from.isEmpty,
      let to = obj["to"]?.stringValue, !to.isEmpty,
      let fromCols = try parseStringList(obj["from_columns"], field: "relationship.from_columns", unique: false),
      let toCols = try parseStringList(obj["to_columns"], field: "relationship.to_columns", unique: false),
      !fromCols.isEmpty, fromCols.count == toCols.count
    else {
      throw ArisooError.invalidConfig("Invalid Ossie relationship definition.")
    }
    let cardinality: OssieRelationship.Cardinality
    if let raw = obj["cardinality"]?.stringValue {
      guard let parsed = OssieRelationship.Cardinality(rawValue: raw) else {
        throw ArisooError.invalidConfig("Invalid Ossie relationship cardinality '\(raw)'.")
      }
      cardinality = parsed
    } else {
      cardinality = .manyToOne
    }
    return OssieRelationship(
      name: name, from: from, to: to, fromColumns: fromCols, toColumns: toCols,
      cardinality: cardinality, aiContext: try obj["ai_context"].map(OssieAIContext.parse))
  }

  private static func optionalString(_ value: JSONValue?, field: String) throws -> String? {
    guard let value else { return nil }
    guard let s = value.stringValue else {
      throw ArisooError.invalidConfig("Ossie '\(field)' must be a string.")
    }
    return s
  }

  private static func parseStringList(
    _ value: JSONValue?, field: String, unique: Bool
  ) throws -> [String]? {
    guard let value else { return nil }
    guard let arr = value.arrayValue else {
      throw ArisooError.invalidConfig("Ossie '\(field)' must be an array of strings.")
    }
    let list = try arr.map { item -> String in
      guard let s = item.stringValue, !s.isEmpty else {
        throw ArisooError.invalidConfig("Ossie '\(field)' entries must be non-empty strings.")
      }
      return s
    }
    if unique, Set(list).count != list.count {
      throw ArisooError.invalidConfig("Ossie '\(field)' must contain unique values.")
    }
    return list
  }

  public func visible(tenant: String, domain: String) -> [Entry] {
    var byID: [String: Entry] = [:]
    for entry in entries where entry.domain == domain {
      if entry.tenant == tenant {
        byID[entry.id] = entry
      } else if tenant != "shared", entry.tenant == "shared",
        entry.classification == .public || entry.classification == .internalUse
      {
        if byID[entry.id] == nil {
          byID[entry.id] = entry
        }
      }
    }
    return byID.values.sorted { ($0.id, $0.tenant, $0.domain) < ($1.id, $1.tenant, $1.domain) }
  }

  /// Loads a regular SQL file limited to the semantic directory and verifies its SHA-256 pin.
  public func verifiedSQL(for entry: Entry) throws -> String {
    guard let file = entry.sqlFile, let digest = entry.sqlSHA256,
      !file.hasPrefix("/"), !file.split(separator: "/").contains(".."), file.hasSuffix(".sql"),
      digest.wholeMatch(of: /[0-9a-f]{64}/) != nil
    else { throw ArisooError.invalidConfig("Metric SQL requires a relative file and SHA-256 pin.") }
    let url = directory.appending(path: file).resolvingSymlinksInPath()
    let attributes = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
    guard url.path.hasPrefix(directory.path + "/"), attributes.isRegularFile == true,
      let size = attributes.fileSize, size <= 256 * 1024,
      try DocumentExtractor.digest(of: url) == digest
    else { throw ArisooError.invalidData("Metric SQL did not match its verified definition.") }
    let bytes = try Data(contentsOf: url)
    guard SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == digest,
      let sql = String(data: bytes, encoding: .utf8), !sql.utf8.contains(0)
    else { throw ArisooError.invalidData("Metric SQL did not match its verified definition.") }
    return sql
  }

  /// Instance-wide glossary export requires explicit public classification and shared ownership.
  /// `ai_context` is strictly advisory and never included as authoritative definition or grant.
  public func publicGlossary() throws -> [String: String] {
    let restricted = entries.filter { $0.classification == .nda || $0.classification == .restricted }
    let restrictedIDs = Set(restricted.map(\.id))
    let restrictedTitles = Set(restricted.map { $0.title.precomposedStringWithCanonicalMapping.lowercased() })
    var glossary: [String: String] = [:]
    for entry in entries where entry.tenant == "shared" && entry.classification == .public {
      guard !restrictedIDs.contains(entry.id),
        !restrictedTitles.contains(entry.title.precomposedStringWithCanonicalMapping.lowercased())
      else { throw ArisooError.invalidConfig("A glossary entry conflicts with a restricted term.") }
      guard glossary.updateValue(entry.description, forKey: entry.title) == nil else {
        throw ArisooError.invalidConfig("Duplicate public glossary term.")
      }
    }
    return glossary
  }
}
