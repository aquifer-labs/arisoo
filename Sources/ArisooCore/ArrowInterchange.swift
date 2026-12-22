import Foundation

/// Maps DuckDB column types to Apache Arrow C Data Interface format strings.
public enum ArisooArrowFormat {
  public static func formatString(for duckDBType: String) -> String {
    let upper = duckDBType.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if upper.contains("BIGINT") || upper == "INT8" || upper == "LONG" { return "l" }
    if upper.contains("INTEGER") || upper == "INT4" || upper == "INT" { return "i" }
    if upper.contains("SMALLINT") || upper == "INT2" || upper == "SHORT" { return "s" }
    if upper.contains("TINYINT") || upper == "INT1" { return "c" }
    if upper.contains("UBIGINT") { return "L" }
    if upper.contains("UINTEGER") { return "I" }
    if upper.contains("DOUBLE") || upper == "FLOAT8" { return "g" }
    if upper.contains("FLOAT") || upper == "REAL" || upper == "FLOAT4" { return "f" }
    if upper.contains("BOOL") { return "b" }
    if upper.contains("TIMESTAMPTZ") || upper.contains("WITH TIME ZONE") { return "tsu:UTC" }
    if upper.contains("TIMESTAMP") { return "tsu:" }
    if upper == "DATE" { return "tdD" }
    if upper.contains("BLOB") || upper.contains("BYTEA") { return "z" }
    if upper.contains("VARCHAR") || upper.contains("CHAR") || upper.contains("TEXT")
      || upper.contains("STRING") || upper.contains("UUID")
    {
      return "u"
    }
    if upper == "NULL" || upper == "SQLNULL" { return "n" }
    return "u"
  }
}

/// Field descriptor aligned with Apache Arrow `ArrowSchema` metadata.
public struct ArisooArrowField: Sendable, Codable, Equatable {
  public let name: String
  public let arrowFormat: String
  public let duckDBType: String
  public let nullable: Bool

  public init(name: String, duckDBType: String, nullable: Bool) {
    self.name = name
    self.duckDBType = duckDBType
    self.arrowFormat = ArisooArrowFormat.formatString(for: duckDBType)
    self.nullable = nullable
  }
}

/// Contiguous column storage aligned with Apache Arrow's C Data Interface buffer layout
/// (LSB-first validity bitmap, exact null count, and packed value/offset buffers).
public enum ArisooColumnBuffer: Sendable, Equatable {
  case int64(values: ContiguousArray<Int64>, validity: [UInt8], nullCount: Int)
  case float64(values: ContiguousArray<Double>, validity: [UInt8], nullCount: Int)
  case bool(packedBits: ContiguousArray<UInt8>, validity: [UInt8], nullCount: Int)
  case utf8(
    offsets: ContiguousArray<Int32>,
    bytes: ContiguousArray<UInt8>,
    validity: [UInt8],
    nullCount: Int
  )

  public var nullCount: Int {
    switch self {
    case .int64(_, _, let count),
      .float64(_, _, let count),
      .bool(_, _, let count),
      .utf8(_, _, _, let count):
      count
    }
  }

  /// Checks the LSB-first Arrow validity bit for row `index`.
  public func isValid(at index: Int) -> Bool {
    let bitmap: [UInt8]
    switch self {
    case .int64(_, let v, _),
      .float64(_, let v, _),
      .bool(_, let v, _),
      .utf8(_, _, let v, _):
      bitmap = v
    }
    let byteIndex = index / 8
    guard bitmap.indices.contains(byteIndex) else { return false }
    return (bitmap[byteIndex] & (1 << (index % 8))) != 0
  }
}

/// Columnar batch mirroring Apache Arrow's `RecordBatch` for zero-copy handoff to
/// `apache/arrow-swift`, `apache/spark-connect-swift`, or `mlx-swift`.
public struct ArisooColumnarBatch: Sendable, Equatable {
  public let fields: [ArisooArrowField]
  public let columns: [ArisooColumnBuffer]
  public let rowCount: Int

  public init(fields: [ArisooArrowField], columns: [ArisooColumnBuffer], rowCount: Int) {
    self.fields = fields
    self.columns = columns
    self.rowCount = rowCount
  }

  /// Reads the UTF-8 string value at `(row, column)` when backed by a `.utf8` buffer.
  public func string(at row: Int, column: Int) -> String? {
    guard columns.indices.contains(column),
      case .utf8(let offsets, let bytes, _, _) = columns[column],
      columns[column].isValid(at: row),
      row + 1 < offsets.count
    else { return nil }
    let start = Int(offsets[row])
    let end = Int(offsets[row + 1])
    return String(decoding: bytes[start..<end], as: UTF8.self)
  }
}

public extension QueryTable {
  /// Packs row-oriented `QueryTable` values into Arrow-compatible contiguous column buffers.
  func toColumnarBatch() -> ArisooColumnarBatch {
    let rowCount = rows.count
    let bitmapBytes = (rowCount + 7) / 8
    var fields: [ArisooArrowField] = []
    var buffers: [ArisooColumnBuffer] = []
    fields.reserveCapacity(columns.count)
    buffers.reserveCapacity(columns.count)

    for (colIndex, meta) in columns.enumerated() {
      var validity = [UInt8](repeating: 0, count: bitmapBytes)
      var nullCount = 0
      let format = ArisooArrowFormat.formatString(for: meta.type)

      func markValid(_ rowIndex: Int, _ isValid: Bool) {
        if isValid {
          validity[rowIndex / 8] |= UInt8(1 << (rowIndex % 8))
        } else {
          nullCount += 1
        }
      }

      switch format {
      case "l", "i", "s", "c", "L", "I":
        var values = ContiguousArray<Int64>()
        values.reserveCapacity(rowCount)
        for rowIndex in 0..<rowCount {
          let cell = colIndex < rows[rowIndex].count ? rows[rowIndex][colIndex] : .null
          switch cell {
          case .int64(let v):
            values.append(v)
            markValid(rowIndex, true)
          case .double(let v):
            values.append(Int64(v))
            markValid(rowIndex, true)
          case .bool(let v):
            values.append(v ? 1 : 0)
            markValid(rowIndex, true)
          case .string(let v):
            if let parsed = Int64(v) {
              values.append(parsed)
              markValid(rowIndex, true)
            } else {
              values.append(0)
              markValid(rowIndex, false)
            }
          case .null:
            values.append(0)
            markValid(rowIndex, false)
          }
        }
        fields.append(ArisooArrowField(name: meta.name, duckDBType: meta.type, nullable: nullCount > 0))
        buffers.append(.int64(values: values, validity: validity, nullCount: nullCount))

      case "g", "f":
        var values = ContiguousArray<Double>()
        values.reserveCapacity(rowCount)
        for rowIndex in 0..<rowCount {
          let cell = colIndex < rows[rowIndex].count ? rows[rowIndex][colIndex] : .null
          switch cell {
          case .double(let v):
            values.append(v)
            markValid(rowIndex, true)
          case .int64(let v):
            values.append(Double(v))
            markValid(rowIndex, true)
          case .bool(let v):
            values.append(v ? 1.0 : 0.0)
            markValid(rowIndex, true)
          case .string(let v):
            if let parsed = Double(v) {
              values.append(parsed)
              markValid(rowIndex, true)
            } else {
              values.append(0)
              markValid(rowIndex, false)
            }
          case .null:
            values.append(0)
            markValid(rowIndex, false)
          }
        }
        fields.append(ArisooArrowField(name: meta.name, duckDBType: meta.type, nullable: nullCount > 0))
        buffers.append(.float64(values: values, validity: validity, nullCount: nullCount))

      case "b":
        var packed = ContiguousArray<UInt8>(repeating: 0, count: bitmapBytes)
        for rowIndex in 0..<rowCount {
          let cell = colIndex < rows[rowIndex].count ? rows[rowIndex][colIndex] : .null
          switch cell {
          case .bool(let v):
            if v { packed[rowIndex / 8] |= UInt8(1 << (rowIndex % 8)) }
            markValid(rowIndex, true)
          case .int64(let v):
            if v != 0 { packed[rowIndex / 8] |= UInt8(1 << (rowIndex % 8)) }
            markValid(rowIndex, true)
          case .null:
            markValid(rowIndex, false)
          default:
            markValid(rowIndex, false)
          }
        }
        fields.append(ArisooArrowField(name: meta.name, duckDBType: meta.type, nullable: nullCount > 0))
        buffers.append(.bool(packedBits: packed, validity: validity, nullCount: nullCount))

      default:
        var offsets = ContiguousArray<Int32>()
        offsets.reserveCapacity(rowCount + 1)
        offsets.append(0)
        var bytes = ContiguousArray<UInt8>()
        for rowIndex in 0..<rowCount {
          let cell = colIndex < rows[rowIndex].count ? rows[rowIndex][colIndex] : .null
          if case .null = cell {
            markValid(rowIndex, false)
          } else {
            bytes.append(contentsOf: cell.textRepresentation.utf8)
            markValid(rowIndex, true)
          }
          offsets.append(Int32(bytes.count))
        }
        fields.append(ArisooArrowField(name: meta.name, duckDBType: meta.type, nullable: nullCount > 0))
        buffers.append(.utf8(offsets: offsets, bytes: bytes, validity: validity, nullCount: nullCount))
      }
    }

    return ArisooColumnarBatch(fields: fields, columns: buffers, rowCount: rowCount)
  }
}
