import Foundation

/// A type-safe, `Sendable` JSON value representation.
public indirect enum JSONValue: Codable, Sendable, Equatable {
  case null
  case bool(Bool)
  case integer(Int64)
  case number(Double)
  case string(String)
  case array([JSONValue])
  case object([String: JSONValue])

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
    } else if let value = try? container.decode(Bool.self) {
      self = .bool(value)
    } else if let value = try? container.decode(Int64.self) {
      self = .integer(value)
    } else if let value = try? container.decode(Double.self) {
      self = .number(value)
    } else if let value = try? container.decode(String.self) {
      self = .string(value)
    } else if let value = try? container.decode([JSONValue].self) {
      self = .array(value)
    } else {
      self = .object(try container.decode([String: JSONValue].self))
    }
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .null:
      try container.encodeNil()
    case .bool(let item):
      try container.encode(item)
    case .integer(let item):
      try container.encode(item)
    case .number(let item):
      try container.encode(item)
    case .string(let item):
      try container.encode(item)
    case .array(let item):
      try container.encode(item)
    case .object(let item):
      try container.encode(item)
    }
  }

  public var stringValue: String? {
    guard case .string(let value) = self else { return nil }
    return value
  }

  public var intValue: Int? {
    switch self {
    case .integer(let value):
      Int(exactly: value)
    case .number(let value) where value.rounded() == value:
      Int(exactly: value)
    default:
      nil
    }
  }

  public var int64Value: Int64? {
    guard case .integer(let value) = self else { return nil }
    return value
  }

  public var doubleValue: Double? {
    switch self {
    case .number(let value): value
    case .integer(let value): Double(value)
    default: nil
    }
  }

  public var boolValue: Bool? {
    guard case .bool(let value) = self else { return nil }
    return value
  }

  public var arrayValue: [JSONValue]? {
    guard case .array(let value) = self else { return nil }
    return value
  }

  public var objectValue: [String: JSONValue]? {
    guard case .object(let value) = self else { return nil }
    return value
  }

  public var isValidRequestID: Bool {
    switch self {
    case .null, .integer, .number, .string: true
    default: false
    }
  }

  /// Parses raw UTF-8 JSON bytes into a `JSONValue`.
  public static func parse(data: Data) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: data)
  }

  /// Encodes this value into UTF-8 JSON bytes.
  public func encoded(prettyPrinted: Bool = false) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting =
      prettyPrinted ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(self)
  }

  /// Encodes this value into a UTF-8 JSON string.
  public func jsonString(prettyPrinted: Bool = false) throws -> String {
    let data = try encoded(prettyPrinted: prettyPrinted)
    guard let string = String(data: data, encoding: .utf8) else {
      throw ArisooError.invalidData("Failed to encode JSON as UTF-8.")
    }
    return string
  }

  /// Converts any `Encodable` value into a `JSONValue`.
  public static func from(_ value: some Encodable) throws -> JSONValue {
    let data = try JSONEncoder().encode(value)
    return try JSONDecoder().decode(JSONValue.self, from: data)
  }
}
