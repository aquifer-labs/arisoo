import ArisooCore
import Foundation

/// SwiftData-inspired declarative table model mapped to a lakehouse relation.
public protocol ArisooModel: Sendable, Decodable {
  static var tableName: String { get }
}

/// Column expression for type-safe, fluent predicate and aggregation building.
public struct ColumnExpr: Sendable, Equatable, ExpressibleByStringLiteral {
  public let name: String

  public init(_ name: String) {
    self.name = name
  }

  public init(stringLiteral value: String) {
    self.name = value
  }

  fileprivate func quoted() throws(ArisooError) -> String {
    do {
      return try SQLSyntax.qualifiedName(name).map { try SQLSyntax.identifier($0) }
        .joined(separator: ".")
    } catch let error as ArisooError {
      throw error
    } catch {
      throw ArisooError.invalidConfig("Invalid column identifier '\(name)'.")
    }
  }
}

/// Convenience factory mirroring Spark Connect's `col(...)` helper.
public func col(_ name: String) -> ColumnExpr {
  ColumnExpr(name)
}

/// Scalar literal encoded safely into SQL for typed predicates.
public enum PredicateValue: Sendable, Equatable,
  ExpressibleByStringLiteral,
  ExpressibleByIntegerLiteral,
  ExpressibleByFloatLiteral,
  ExpressibleByBooleanLiteral,
  ExpressibleByNilLiteral
{
  case string(String)
  case int(Int64)
  case double(Double)
  case bool(Bool)
  case null

  public init(stringLiteral value: String) { self = .string(value) }
  public init(integerLiteral value: Int64) { self = .int(value) }
  public init(floatLiteral value: Double) { self = .double(value) }
  public init(booleanLiteral value: Bool) { self = .bool(value) }
  public init(nilLiteral: ()) { self = .null }

  fileprivate var sqlLiteral: String {
    switch self {
    case .string(let value): SQLSyntax.literal(value)
    case .int(let value): String(value)
    case .double(let value): value.isFinite ? String(value) : "NULL"
    case .bool(let value): value ? "TRUE" : "FALSE"
    case .null: "NULL"
    }
  }
}

/// Composable predicate expression inspired by SwiftData `#Predicate` and Spark `Column`.
public indirect enum PredicateExpr: Sendable, Equatable {
  case comparison(ColumnExpr, String, PredicateValue)
  case isNull(ColumnExpr, negated: Bool)
  case `in`(ColumnExpr, [PredicateValue])
  case raw(String)
  case and(PredicateExpr, PredicateExpr)
  case or(PredicateExpr, PredicateExpr)
  case not(PredicateExpr)

  fileprivate func renderSQL() throws(ArisooError) -> String {
    switch self {
    case .comparison(let column, let op, let value):
      let q = try column.quoted()
      if value == .null {
        return op == "=" ? "\(q) IS NULL" : "\(q) IS NOT NULL"
      }
      return "\(q) \(op) \(value.sqlLiteral)"
    case .isNull(let column, let negated):
      let q = try column.quoted()
      return negated ? "\(q) IS NOT NULL" : "\(q) IS NULL"
    case .in(let column, let values):
      guard !values.isEmpty else { return "FALSE" }
      let q = try column.quoted()
      let list = values.map(\.sqlLiteral).joined(separator: ", ")
      return "\(q) IN (\(list))"
    case .raw(let expr):
      let trimmed = trimmedSQL(expr)
      guard !trimmed.isEmpty, !trimmed.contains(";") else {
        throw ArisooError.invalidSQL("Invalid predicate expression.")
      }
      return "(\(trimmed))"
    case .and(let lhs, let rhs):
      return "(\(try lhs.renderSQL()) AND \(try rhs.renderSQL()))"
    case .or(let lhs, let rhs):
      return "(\(try lhs.renderSQL()) OR \(try rhs.renderSQL()))"
    case .not(let inner):
      return "(NOT \(try inner.renderSQL()))"
    }
  }
}

public func == (lhs: ColumnExpr, rhs: PredicateValue) -> PredicateExpr {
  .comparison(lhs, "=", rhs)
}

public func != (lhs: ColumnExpr, rhs: PredicateValue) -> PredicateExpr {
  .comparison(lhs, "<>", rhs)
}

public func > (lhs: ColumnExpr, rhs: PredicateValue) -> PredicateExpr {
  .comparison(lhs, ">", rhs)
}

public func >= (lhs: ColumnExpr, rhs: PredicateValue) -> PredicateExpr {
  .comparison(lhs, ">=", rhs)
}

public func < (lhs: ColumnExpr, rhs: PredicateValue) -> PredicateExpr {
  .comparison(lhs, "<", rhs)
}

public func <= (lhs: ColumnExpr, rhs: PredicateValue) -> PredicateExpr {
  .comparison(lhs, "<=", rhs)
}

public func && (lhs: PredicateExpr, rhs: PredicateExpr) -> PredicateExpr {
  .and(lhs, rhs)
}

public func || (lhs: PredicateExpr, rhs: PredicateExpr) -> PredicateExpr {
  .or(lhs, rhs)
}

public extension ColumnExpr {
  var isNull: PredicateExpr { .isNull(self, negated: false) }
  var isNotNull: PredicateExpr { .isNull(self, negated: true) }

  func `in`(_ values: [PredicateValue]) -> PredicateExpr {
    .in(self, values)
  }

  func `in`(_ strings: [String]) -> PredicateExpr {
    .in(self, strings.map(PredicateValue.string))
  }
}

/// Aggregate expression used by `ArisooDataFrame.agg(...)`.
public struct AggExpr: Sendable, Equatable {
  public let sql: String

  private init(sql: String) {
    self.sql = sql
  }

  public static func count(alias: String = "count") -> AggExpr {
    AggExpr(sql: "COUNT(*) AS \"\(alias.replacing("\"", with: "\"\""))\"")
  }

  public static func sum(_ column: String, alias: String? = nil) -> AggExpr {
    let target = alias ?? "sum_\(column)"
    return AggExpr(sql: "SUM(\"\(column.replacing("\"", with: "\"\""))\") AS \"\(target.replacing("\"", with: "\"\""))\"")
  }

  public static func avg(_ column: String, alias: String? = nil) -> AggExpr {
    let target = alias ?? "avg_\(column)"
    return AggExpr(sql: "AVG(\"\(column.replacing("\"", with: "\"\""))\") AS \"\(target.replacing("\"", with: "\"\""))\"")
  }

  public static func min(_ column: String, alias: String? = nil) -> AggExpr {
    let target = alias ?? "min_\(column)"
    return AggExpr(sql: "MIN(\"\(column.replacing("\"", with: "\"\""))\") AS \"\(target.replacing("\"", with: "\"\""))\"")
  }

  public static func max(_ column: String, alias: String? = nil) -> AggExpr {
    let target = alias ?? "max_\(column)"
    return AggExpr(sql: "MAX(\"\(column.replacing("\"", with: "\"\""))\") AS \"\(target.replacing("\"", with: "\"\""))\"")
  }
}

/// Row-major contiguous `Float` buffer ready for zero-copy Apple Silicon `mlx-swift` ingestion
/// (`MLXArray(buffer, [rows, cols])`) without adding MLX to the core daemon binary.
public struct ColumnarFloatMatrix: Sendable, Equatable {
  public let columns: [String]
  public let rowCount: Int
  public let columnCount: Int
  public let storage: ContiguousArray<Float>

  public init(columns: [String], rowCount: Int, storage: ContiguousArray<Float>) {
    self.columns = columns
    self.rowCount = rowCount
    self.columnCount = columns.count
    self.storage = storage
  }

  /// Exposes the underlying contiguous float buffer directly for `MLXArray` or Accelerate vDSP.
  public func withUnsafeBufferPointer<R>(
    _ body: (UnsafeBufferPointer<Float>) throws -> R
  ) rethrows -> R {
    try storage.withUnsafeBufferPointer(body)
  }

  /// Reads element at `(row, column)`.
  public subscript(row: Int, column: Int) -> Float {
    storage[row * columnCount + column]
  }
}

/// Lazy fluent DataFrame API modeled after `apache/spark-connect-swift` over any `QueryExecutor`.
public struct ArisooDataFrame: Sendable {
  private let executor: any QueryExecutor
  private let sourceTable: String
  private let catalogPrefix: String?
  private var projections: [String] = []
  private var excludedColumns: [String] = []
  private var predicates: [PredicateExpr] = []
  private var groupColumns: [String] = []
  private var aggregations: [AggExpr] = []
  private var orderings: [(column: String, descending: Bool)] = []
  private var rowLimit: Int?

  init(executor: any QueryExecutor, table: String, catalogPrefix: String? = nil) {
    self.executor = executor
    self.sourceTable = table
    self.catalogPrefix = catalogPrefix
  }

  /// Selects explicit column names or aliases.
  public func select(_ columns: String...) -> ArisooDataFrame {
    var copy = self
    copy.projections = columns
    copy.aggregations = []
    return copy
  }

  /// Excludes columns using DuckDB's native `EXCLUDE (...)` projection.
  public func excluding(_ columns: String...) -> ArisooDataFrame {
    var copy = self
    copy.excludedColumns.append(contentsOf: columns)
    return copy
  }

  /// Appends a typed predicate filter.
  public func filter(_ predicate: PredicateExpr) -> ArisooDataFrame {
    var copy = self
    copy.predicates.append(predicate)
    return copy
  }

  /// Appends a raw SQL filter expression.
  public func filterSQL(_ expression: String) -> ArisooDataFrame {
    filter(.raw(expression))
  }

  /// Sets grouping columns for aggregation.
  public func groupBy(_ columns: String...) -> ArisooDataFrame {
    var copy = self
    copy.groupColumns = columns
    return copy
  }

  /// Applies aggregations alongside any configured `groupBy` columns.
  public func agg(_ aggs: AggExpr...) -> ArisooDataFrame {
    var copy = self
    copy.aggregations = aggs
    return copy
  }

  /// Appends an ordering clause.
  public func orderBy(_ column: String, descending: Bool = false) -> ArisooDataFrame {
    var copy = self
    copy.orderings.append((column, descending))
    return copy
  }

  /// Caps the number of returned rows.
  public func limit(_ count: Int) -> ArisooDataFrame {
    var copy = self
    copy.rowLimit = max(0, count)
    return copy
  }

  /// Lowers this lazy DataFrame plan into executable DuckDB SQL using Swift 6 typed throws.
  public func buildSQL() throws(ArisooError) -> String {
    let tableRef: String
    do {
      let parts = try SQLSyntax.modelParts(sourceTable, catalogPrefix: catalogPrefix)
      tableRef = try parts.map(SQLSyntax.identifier).joined(separator: ".")
    } catch let error as ArisooError {
      throw error
    } catch {
      throw ArisooError.invalidConfig("Invalid table name '\(sourceTable)'.")
    }

    let selectList: String
    if !aggregations.isEmpty {
      var groups: [String] = []
      groups.reserveCapacity(groupColumns.count)
      for column in groupColumns { groups.append(try quoteColumn(column)) }
      selectList = (groups + aggregations.map(\.sql)).joined(separator: ", ")
    } else if !projections.isEmpty {
      var cols: [String] = []
      cols.reserveCapacity(projections.count)
      for column in projections { cols.append(try quoteColumn(column)) }
      selectList = cols.joined(separator: ", ")
    } else if !excludedColumns.isEmpty {
      var excl: [String] = []
      excl.reserveCapacity(excludedColumns.count)
      for column in excludedColumns { excl.append(try quoteColumn(column)) }
      selectList = "* EXCLUDE (\(excl.joined(separator: ", ")))"
    } else {
      selectList = "*"
    }

    var sql = "SELECT \(selectList) FROM \(tableRef)"
    if !predicates.isEmpty {
      var clauses: [String] = []
      clauses.reserveCapacity(predicates.count)
      for predicate in predicates { clauses.append(try predicate.renderSQL()) }
      sql += " WHERE " + clauses.joined(separator: " AND ")
    }
    if !groupColumns.isEmpty {
      var groups: [String] = []
      groups.reserveCapacity(groupColumns.count)
      for column in groupColumns { groups.append(try quoteColumn(column)) }
      sql += " GROUP BY " + groups.joined(separator: ", ")
    }
    if !orderings.isEmpty {
      var orders: [String] = []
      orders.reserveCapacity(orderings.count)
      for item in orderings {
        let q = try quoteColumn(item.column)
        orders.append(item.descending ? "\(q) DESC" : "\(q) ASC")
      }
      sql += " ORDER BY " + orders.joined(separator: ", ")
    }
    if let rowLimit {
      sql += " LIMIT \(rowLimit)"
    }
    return sql
  }

  /// Executes the lazy plan and returns raw budgeted rows.
  public func collect(budget: QueryBudget = .internalDefault) async throws -> QueryTable {
    let sql = try buildSQL()
    return try await executor.query(sql, budget: budget)
  }

  /// Executes the lazy plan and decodes rows into typed Swift structs (`ArisooModel` / `Decodable`).
  public func collect<Row: Decodable & Sendable>(
    as type: Row.Type,
    budget: QueryBudget = .internalDefault
  ) async throws -> [Row] {
    let table = try await collect(budget: budget)
    let names = table.columns.map(\.name)
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    var output: [Row] = []
    output.reserveCapacity(table.rows.count)
    for row in table.rows {
      var object: [String: JSONValue] = [:]
      for (index, name) in names.enumerated() where index < row.count {
        object[name] = row[index].jsonValue
      }
      let data = try encoder.encode(JSONValue.object(object))
      output.append(try decoder.decode(Row.self, from: data))
    }
    return output
  }

  /// Executes the lazy plan and packs results into an Arrow-compatible columnar batch.
  public func collectColumnar(
    budget: QueryBudget = .internalDefault
  ) async throws -> ArisooColumnarBatch {
    try await collect(budget: budget).toColumnarBatch()
  }

  /// Collects numeric columns into a row-major contiguous float buffer for Apple Silicon MLX/vDSP.
  public func toFloatMatrix(
    columns: [String],
    budget: QueryBudget = .internalDefault
  ) async throws -> ColumnarFloatMatrix {
    guard !columns.isEmpty else {
      throw ArisooError.invalidConfig("toFloatMatrix requires at least one column.")
    }
    var copy = self
    copy.projections = columns
    copy.aggregations = []
    let table = try await copy.collect(budget: budget)
    var storage = ContiguousArray<Float>()
    storage.reserveCapacity(table.rows.count * columns.count)
    for row in table.rows {
      for index in 0..<columns.count {
        guard index < row.count else {
          storage.append(.nan)
          continue
        }
        switch row[index] {
        case .int64(let value): storage.append(Float(value))
        case .double(let value): storage.append(Float(value))
        case .bool(let value): storage.append(value ? 1.0 : 0.0)
        case .string(let value): storage.append(Float(value) ?? .nan)
        case .null: storage.append(.nan)
        }
      }
    }
    return ColumnarFloatMatrix(columns: columns, rowCount: table.rows.count, storage: storage)
  }

  private func quoteColumn(_ name: String) throws(ArisooError) -> String {
    do {
      return try SQLSyntax.qualifiedName(name).map { try SQLSyntax.identifier($0) }
        .joined(separator: ".")
    } catch let error as ArisooError {
      throw error
    } catch {
      throw ArisooError.invalidConfig("Invalid column identifier '\(name)'.")
    }
  }
}

/// Actor session mirroring `apache/spark-connect-swift`'s `SparkSession.builder`.
public actor ArisooSession {
  public struct Builder: Sendable {
    private var executor: (any QueryExecutor)?
    private var catalog: String?

    public init() {}

    public func engine(_ executor: any QueryExecutor) -> Builder {
      var copy = self
      copy.executor = executor
      return copy
    }

    public func catalog(_ alias: String?) -> Builder {
      var copy = self
      copy.catalog = alias
      return copy
    }

    public func build() throws(ArisooError) -> ArisooSession {
      guard let executor else {
        throw ArisooError.invalidConfig("ArisooSession.Builder requires an executor.")
      }
      return ArisooSession(executor: executor, catalogPrefix: catalog)
    }
  }

  public static var builder: Builder { Builder() }

  private let executor: any QueryExecutor
  private let catalogPrefix: String?

  public init(executor: any QueryExecutor, catalogPrefix: String? = nil) {
    self.executor = executor
    self.catalogPrefix = catalogPrefix
  }

  /// Opens a lazy DataFrame over a named table or model.
  public nonisolated func table(_ name: String) -> ArisooDataFrame {
    ArisooDataFrame(executor: executor, table: name, catalogPrefix: catalogPrefix)
  }

  /// Opens a lazy DataFrame bound to a SwiftData-style `ArisooModel`.
  public nonisolated func table<M: ArisooModel>(_ model: M.Type) -> ArisooDataFrame {
    ArisooDataFrame(executor: executor, table: M.tableName, catalogPrefix: catalogPrefix)
  }

  /// Compiles ArisooSQL/YQL conveniences and executes through the session's `QueryExecutor`.
  public func sql(
    _ query: String,
    params: [String: String] = [:],
    budget: QueryBudget = .internalDefault
  ) async throws -> QueryTable {
    let compiled = try ArisooSQLCompiler.compile(
      query, params: params, catalogPrefix: catalogPrefix
    )
    return try await executor.query(compiled.sql, budget: budget)
  }
}
