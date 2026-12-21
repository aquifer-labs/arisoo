import ArisooCore
import CDuckDB

extension duckdb_type {
  var supportsDirectDecoding: Bool {
    switch self {
    case DUCKDB_TYPE_BOOLEAN, DUCKDB_TYPE_TINYINT, DUCKDB_TYPE_SMALLINT, DUCKDB_TYPE_INTEGER,
      DUCKDB_TYPE_BIGINT, DUCKDB_TYPE_UTINYINT, DUCKDB_TYPE_USMALLINT, DUCKDB_TYPE_UINTEGER,
      DUCKDB_TYPE_UBIGINT, DUCKDB_TYPE_FLOAT, DUCKDB_TYPE_DOUBLE, DUCKDB_TYPE_VARCHAR,
      DUCKDB_TYPE_DATE, DUCKDB_TYPE_TIMESTAMP, DUCKDB_TYPE_SQLNULL:
      true
    default:
      false
    }
  }

  var columnName: String {
    switch self {
    case DUCKDB_TYPE_BOOLEAN: "BOOLEAN"
    case DUCKDB_TYPE_TINYINT: "TINYINT"
    case DUCKDB_TYPE_SMALLINT: "SMALLINT"
    case DUCKDB_TYPE_INTEGER: "INTEGER"
    case DUCKDB_TYPE_BIGINT: "BIGINT"
    case DUCKDB_TYPE_UTINYINT: "UTINYINT"
    case DUCKDB_TYPE_USMALLINT: "USMALLINT"
    case DUCKDB_TYPE_UINTEGER: "UINTEGER"
    case DUCKDB_TYPE_UBIGINT: "UBIGINT"
    case DUCKDB_TYPE_FLOAT: "FLOAT"
    case DUCKDB_TYPE_DOUBLE: "DOUBLE"
    case DUCKDB_TYPE_VARCHAR: "VARCHAR"
    case DUCKDB_TYPE_DATE: "DATE"
    case DUCKDB_TYPE_TIME: "TIME"
    case DUCKDB_TYPE_TIME_NS: "TIME_NS"
    case DUCKDB_TYPE_TIME_TZ: "TIMETZ"
    case DUCKDB_TYPE_TIMESTAMP: "TIMESTAMP"
    case DUCKDB_TYPE_TIMESTAMP_TZ: "TIMESTAMPTZ"
    case DUCKDB_TYPE_TIMESTAMP_S: "TIMESTAMP_S"
    case DUCKDB_TYPE_TIMESTAMP_MS: "TIMESTAMP_MS"
    case DUCKDB_TYPE_TIMESTAMP_NS: "TIMESTAMP_NS"
    case DUCKDB_TYPE_INTERVAL: "INTERVAL"
    case DUCKDB_TYPE_DECIMAL: "DECIMAL"
    case DUCKDB_TYPE_HUGEINT: "HUGEINT"
    case DUCKDB_TYPE_UHUGEINT: "UHUGEINT"
    case DUCKDB_TYPE_UUID: "UUID"
    case DUCKDB_TYPE_LIST: "LIST"
    case DUCKDB_TYPE_STRUCT: "STRUCT"
    case DUCKDB_TYPE_ARRAY: "ARRAY"
    case DUCKDB_TYPE_MAP: "MAP"
    case DUCKDB_TYPE_UNION: "UNION"
    case DUCKDB_TYPE_ENUM: "ENUM"
    case DUCKDB_TYPE_BLOB: "BLOB"
    case DUCKDB_TYPE_BIT: "BIT"
    case DUCKDB_TYPE_BIGNUM: "BIGNUM"
    case DUCKDB_TYPE_SQLNULL: "NULL"
    default: "DUCKDB_TYPE_\(rawValue)"
    }
  }
}

/// Borrows vector buffers for the lifetime of a single chunk.
struct ResultVector {
  private let type: duckdb_type
  private let data: UnsafeMutableRawPointer?
  private let validity: UnsafeMutablePointer<UInt64>?
  private let decimalStorage: duckdb_type
  private let decimalWidth: UInt8
  private let decimalScale: UInt8

  init(result: inout duckdb_result, chunk: duckdb_data_chunk?, index: Int) throws {
    let column = idx_t(index)
    guard let vector = duckdb_data_chunk_get_vector(chunk, column) else {
      throw ArisooError.databaseError("DuckDB returned a missing result vector.")
    }
    let type = duckdb_column_type(&result, column)
    self.type = type
    data = duckdb_vector_get_data(vector)
    validity = duckdb_vector_get_validity(vector)
    var logicalType = type == DUCKDB_TYPE_DECIMAL ? duckdb_vector_get_column_type(vector) : nil
    defer { duckdb_destroy_logical_type(&logicalType) }
    decimalStorage = logicalType.map(duckdb_decimal_internal_type) ?? DUCKDB_TYPE_INVALID
    decimalWidth = logicalType.map(duckdb_decimal_width) ?? 0
    decimalScale = logicalType.map(duckdb_decimal_scale) ?? 0
  }

  func cell(at row: idx_t, remaining: inout Int) throws -> CellValue? {
    guard remaining > 0 else { return nil }
    let value: CellValue
    let valid = validity.map { duckdb_validity_row_is_valid($0, row) } ?? true
    if type == DUCKDB_TYPE_SQLNULL || !valid {
      value = .null
    } else {
      guard let data else {
        throw ArisooError.databaseError("DuckDB returned a missing result buffer.")
      }
      func read<T>(_ type: T.Type) -> T {
        data.assumingMemoryBound(to: type)[Int(row)]
      }

      switch type {
      case DUCKDB_TYPE_BOOLEAN: value = .bool(read(Bool.self))
      case DUCKDB_TYPE_TINYINT: value = .int64(Int64(read(Int8.self)))
      case DUCKDB_TYPE_SMALLINT: value = .int64(Int64(read(Int16.self)))
      case DUCKDB_TYPE_INTEGER: value = .int64(Int64(read(Int32.self)))
      case DUCKDB_TYPE_BIGINT: value = .int64(read(Int64.self))
      case DUCKDB_TYPE_UTINYINT: value = .int64(Int64(read(UInt8.self)))
      case DUCKDB_TYPE_USMALLINT: value = .int64(Int64(read(UInt16.self)))
      case DUCKDB_TYPE_UINTEGER: value = .int64(Int64(read(UInt32.self)))
      case DUCKDB_TYPE_UBIGINT:
        let number = read(UInt64.self)
        value = Int64(exactly: number).map(CellValue.int64) ?? .string(String(number))
      case DUCKDB_TYPE_FLOAT: value = .double(Double(read(Float.self)))
      case DUCKDB_TYPE_DOUBLE: value = .double(read(Double.self))
      case DUCKDB_TYPE_VARCHAR:
        var string = read(duckdb_string_t.self)
        let length = Int(duckdb_string_t_length(string))
        guard length < remaining else { return nil }
        // duckdb_string_t_data checks duckdb_string_is_inlined before choosing where to read.
        value = try withUnsafeMutablePointer(to: &string) { string in
          guard let chars = duckdb_string_t_data(string) else {
            if length == 0 { return .string("") }
            throw ArisooError.databaseError("DuckDB returned missing VARCHAR data.")
          }
          let bytes = UnsafeRawPointer(chars).assumingMemoryBound(to: UInt8.self)
          let buffer = UnsafeBufferPointer(start: bytes, count: length)
          return .string(String(decoding: buffer, as: UTF8.self))
        }
      default:
        // SELECT casts these types in DuckDB. Non-SELECT statements can return them directly.
        var scalar: duckdb_value?
        switch type {
        case DUCKDB_TYPE_DATE: scalar = duckdb_create_date(read(duckdb_date.self))
        case DUCKDB_TYPE_TIMESTAMP: scalar = duckdb_create_timestamp(read(duckdb_timestamp.self))
        case DUCKDB_TYPE_TIMESTAMP_TZ:
          scalar = duckdb_create_timestamp_tz(read(duckdb_timestamp.self))
        case DUCKDB_TYPE_INTERVAL: scalar = duckdb_create_interval(read(duckdb_interval.self))
        case DUCKDB_TYPE_HUGEINT: scalar = duckdb_create_hugeint(read(duckdb_hugeint.self))
        case DUCKDB_TYPE_UHUGEINT: scalar = duckdb_create_uhugeint(read(duckdb_uhugeint.self))
        case DUCKDB_TYPE_UUID:
          // UUID vectors use signed ordering with the high bit flipped.
          let bits = read(duckdb_hugeint.self)
          scalar = duckdb_create_uuid(
            duckdb_uhugeint(lower: bits.lower, upper: UInt64(bitPattern: bits.upper) ^ (1 << 63))
          )
        case DUCKDB_TYPE_DECIMAL:
          let number: duckdb_hugeint
          switch decimalStorage {
          case DUCKDB_TYPE_SMALLINT: number = Self.hugeInt(Int64(read(Int16.self)))
          case DUCKDB_TYPE_INTEGER: number = Self.hugeInt(Int64(read(Int32.self)))
          case DUCKDB_TYPE_BIGINT: number = Self.hugeInt(read(Int64.self))
          case DUCKDB_TYPE_HUGEINT: number = read(duckdb_hugeint.self)
          default: throw ArisooError.databaseError("DuckDB returned invalid DECIMAL storage.")
          }
          scalar = duckdb_create_decimal(
            duckdb_decimal(width: decimalWidth, scale: decimalScale, value: number)
          )
        default:
          throw ArisooError.databaseError("Unsupported DuckDB result type \(type.columnName).")
        }
        defer { duckdb_destroy_value(&scalar) }
        guard let formatted = duckdb_get_varchar(scalar) else {
          throw ArisooError.databaseError("DuckDB could not format a \(type.columnName) value.")
        }
        defer { duckdb_free(formatted) }
        value = .string(String(cString: formatted))
      }
    }

    // Estimate UTF-8 output plus one byte per cell so nulls and empty strings cost space.
    let length = value.textRepresentation.utf8.count
    guard length < remaining else { return nil }
    remaining -= length + 1
    return value
  }

  private static func hugeInt(_ value: Int64) -> duckdb_hugeint {
    duckdb_hugeint(lower: UInt64(bitPattern: value), upper: value < 0 ? -1 : 0)
  }
}
