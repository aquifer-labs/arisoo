import ArisooCore
import Compression
import Foundation
import zlib

/// Reads the cached values in modern Numbers tables from their ZIP/IWA representation.
public enum NumbersReader {
  public struct Table: Sendable, Equatable {
    public let name: String
    public let rows: [[String?]]
  }

  private static let limit = 64 * 1024 * 1024
  private static let malformed = ArisooError.invalidData("Invalid or unsupported Numbers workbook.")

  public static func read(_ url: URL) throws -> [Table] {
    guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= limit else {
      throw malformed
    }
    return try read(Data(contentsOf: url, options: .mappedIfSafe))
  }

  public static func read(_ data: Data) throws -> [Table] {
    let source = Array(data)
    var objects: [UInt64: Object] = [:]
    var total = 0
    for member in try entries(source) {
      var stream = Cursor(bytes: try inflate(source, member: member))
      var archive: [UInt8] = []
      while !stream.done {
        guard try stream.byte() == 0 else { throw malformed }
        let count = Int(try stream.little(3))
        let block = try snappy(Array(stream.take(count)))
        total += block.count
        guard total <= limit else { throw malformed }
        archive.append(contentsOf: block)
      }
      var cursor = Cursor(bytes: archive)
      while !cursor.done {
        let header = try fields(cursor.take(cursor.length()))
        guard let id = header.varint(1) else { throw malformed }
        for metadata in header.parts[2] ?? [] {
          let message = try fields(metadata.bytes)
          guard let type = message.varint(1), let length = message.varint(3),
            let count = Int(exactly: length)
          else { throw malformed }
          let body = try cursor.take(count)
          if [1, 2, 6000, 6001, 6002, 6005].contains(type) {
            guard objects.updateValue(Object(type: type, body: body), forKey: id) == nil else {
              throw malformed
            }
          }
        }
      }
    }
    guard let root = objects[1], root.type == 1 else { throw malformed }
    var tables: [Table] = []
    var remainingCells = 1_000_000
    for sheetRef in try fields(root.body).parts[1] ?? [] {
      let sheet = try lookup(sheetRef, type: 2, in: objects)
      let name = sheet.text(1) ?? "Sheet"
      for item in sheet.parts[2] ?? [] {
        guard let object = objects[try reference(item)], object.type == 6000 else { continue }
        let info = try fields(object.body)
        guard let modelRef = info.parts[2]?.first else { throw malformed }
        let model = try lookup(modelRef, type: 6001, in: objects)
        guard let storeField = model.parts[4]?.first,
          let rows = model.varint(6), let columns = model.varint(7),
          rows <= 100_000, columns > 0, columns <= 1024,
          rows * columns <= remainingCells
        else { throw malformed }
        remainingCells -= Int(rows * columns)
        let store = try fields(storeField.bytes)
        let grid = try table(
          store: store, rows: Int(rows), columns: Int(columns), objects: objects)
        let title = model.text(8).map { name + " / " + $0 } ?? name
        tables.append(Table(name: title, rows: grid))
      }
    }
    return tables
  }

  private static func table(
    store: Fields, rows: Int, columns: Int, objects: [UInt64: Object]
  ) throws -> [[String?]] {
    var grid = [[String?]](repeating: [String?](repeating: nil, count: columns), count: rows)
    var strings: [UInt64: String] = [:]
    if let shared = store.parts[4]?.first {
      for entry in try lookup(shared, type: 6005, in: objects).parts[3] ?? [] {
        let value = try fields(entry.bytes)
        if let key = value.varint(1), let text = value.text(3) { strings[key] = text }
      }
    }
    guard let tileStorage = store.parts[3]?.first else { return grid }
    var offsets: [UInt64: UInt64] = [:]
    if let tree = store.parts[9]?.first {
      for entry in try fields(tree.bytes).parts[1] ?? [] {
        let node = try fields(entry.bytes)
        guard let key = node.varint(1), let index = node.varint(2), key <= rows else {
          throw malformed
        }
        offsets[index] = key
      }
    }
    let tiles = try fields(tileStorage.bytes).parts[1] ?? []
    var populated = Set<Int>()
    for (index, record) in tiles.enumerated() {
      let entry = try fields(record.bytes)
      let tileIndex = entry.varint(1).flatMap { $0 <= rows ? $0 : nil }
      guard let ref = entry.parts[2]?.first,
        let start = offsets[UInt64(index)] ?? tileIndex.map({ $0 * 256 }), start <= rows
      else { throw malformed }
      let tile = try lookup(ref, type: 6002, in: objects)
      for record in tile.parts[5] ?? [] {
        let row = try fields(record.bytes)
        guard let relative = row.varint(1), relative < rows - Int(start),
          let count = row.varint(2)
        else { throw malformed }
        guard count > 0 else { continue }
        let rowIndex = Int(start + relative)
        guard populated.insert(rowIndex).inserted, let records = row.parts[6]?.first?.bytes,
          let offsets = row.parts[7]?.first?.bytes, offsets.count.isMultiple(of: 2)
        else { throw malformed }
        let width = row.varint(8) == 1 ? 4 : 1
        var entries: [(column: Int, offset: Int)] = []
        for column in 0..<(offsets.count / 2) {
          let offset = Int(try little(offsets, at: column * 2, count: 2))
          if offset == 0xffff { continue }
          guard column < columns, offset * width < records.count else { throw malformed }
          entries.append((column, offset * width))
        }
        guard entries.count == count else { throw malformed }
        entries.sort { $0.offset < $1.offset }
        for (index, entry) in entries.enumerated() {
          let end = index + 1 < entries.count ? entries[index + 1].offset : records.count
          guard entry.offset < end else { throw malformed }
          let startIndex = records.startIndex + entry.offset
          grid[rowIndex][entry.column] = try cell(records[startIndex..<(records.startIndex + end)], strings)
        }
      }
    }
    return grid
  }

  private static func cell(_ bytes: ArraySlice<UInt8>, _ strings: [UInt64: String]) throws -> String? {
    guard bytes.count >= 12, bytes.first == 5 else { throw malformed }
    let flags = try little(bytes, at: 8, count: 4)
    var cursor = Cursor(bytes: Array(bytes), offset: 12)
    var decimal: String?
    var number: Double?
    var date: Double?
    var text: String?
    if flags & 1 != 0 {
      let encoded = Array(try cursor.take(16))
      let exponent = (Int(encoded[15] & 127) * 128 + Int(encoded[14] >> 1)) - 6176
      var coefficient = UInt128(encoded[14] & 1)
      for byte in encoded.prefix(14).reversed() { coefficient = coefficient * 256 + UInt128(byte) }
      let sign = encoded[15] & 128 == 0 ? "" : "-"
      decimal = sign + String(coefficient) + (exponent == 0 ? "" : "e\(exponent)")
    }
    if flags & 2 != 0 { number = Double(bitPattern: try cursor.little(8)) }
    if flags & 4 != 0 { date = Double(bitPattern: try cursor.little(8)) }
    if flags & 8 != 0 { text = strings[try cursor.little(4)] }
    switch bytes[bytes.startIndex + 1] {
    case 0: return nil
    case 2, 10: return decimal ?? number.map { String($0) }
    case 3:
      guard let text else { throw malformed }
      return text
    case 5:
      guard let date, date.isFinite, abs(date) < 1e12 else { throw malformed }
      return Date(timeIntervalSinceReferenceDate: date).ISO8601Format()
    case 6: return number.map { $0 != 0 ? "true" : "false" }
    case 7: return number.map { String($0) }
    case 8: return "#ERROR"
    default:
      // shortcut: v5 scalar cells only, add rich text and legacy cell decoding with fixtures.
      throw malformed
    }
  }

  private struct Member {
    let offset: Int
    let size: Int
    let packedSize: Int
    let method: UInt64
    let checksum: UInt64
  }

  private static func entries(_ bytes: [UInt8]) throws -> [Member] {
    guard bytes.count >= 22, bytes.count <= limit else { throw malformed }
    let start = max(0, bytes.count - 65_557)
    guard let end = try stride(from: bytes.count - 22, through: start, by: -1).first(where: {
      try little(bytes[...], at: $0, count: 4) == 0x06054b50
        && little(bytes[...], at: $0 + 20, count: 2) == bytes.count - $0 - 22
    }) else { throw malformed }
    var footer = Cursor(bytes: bytes, offset: end + 4)
    guard try footer.little(4) == 0 else { throw malformed }
    let entriesOnDisk = try footer.little(2)
    let count = try footer.little(2)
    let size = try footer.little(4)
    let directory = try footer.little(4)
    guard count == entriesOnDisk, count < 10_000, directory + size == end else { throw malformed }
    var cursor = Cursor(bytes: bytes, offset: Int(directory))
    var members: [Member] = []
    var unpacked = 0
    for _ in 0..<count {
      guard try cursor.little(4) == 0x02014b50 else { throw malformed }
      _ = try cursor.take(4)
      let flags = try cursor.little(2)
      let method = try cursor.little(2)
      _ = try cursor.take(4)
      let crc = try cursor.little(4)
      let packed = Int(try cursor.little(4))
      let length = Int(try cursor.little(4))
      let nameLength = Int(try cursor.little(2))
      let extraLength = Int(try cursor.little(2))
      let commentLength = Int(try cursor.little(2))
      guard try cursor.little(2) == 0 else { throw malformed }
      _ = try cursor.take(6)
      let local = Int(try cursor.little(4))
      let name = String(decoding: try cursor.take(nameLength), as: UTF8.self)
      _ = try cursor.take(extraLength + commentLength)
      guard name.hasPrefix("Index/"), name.hasSuffix(".iwa") else { continue }
      guard flags & 1 == 0, length > 0, length <= limit, local < directory else { throw malformed }
      var header = Cursor(bytes: bytes, offset: local)
      guard try header.little(4) == 0x04034b50 else { throw malformed }
      _ = try header.take(22)
      let localName = Int(try header.little(2))
      let localExtra = Int(try header.little(2))
      _ = try header.take(localName + localExtra)
      unpacked += length
      guard header.offset + packed <= directory, unpacked <= limit else { throw malformed }
      members.append(Member(
        offset: header.offset, size: length, packedSize: packed, method: method, checksum: crc))
    }
    guard cursor.offset == end else { throw malformed }
    return members
  }

  private static func inflate(_ source: [UInt8], member: Member) throws -> [UInt8] {
    let result: [UInt8]
    switch member.method {
    case 0:
      guard member.size == member.packedSize else { throw malformed }
      result = Array(source[member.offset..<(member.offset + member.size)])
    case 8:
      var output = [UInt8](repeating: 0, count: member.size + 1)
      let count = source.withUnsafeBufferPointer { input in
        output.withUnsafeMutableBufferPointer { destination in
          compression_decode_buffer(
            destination.baseAddress!, destination.count, input.baseAddress! + member.offset,
            member.packedSize, nil, COMPRESSION_ZLIB)
        }
      }
      guard count == member.size else { throw malformed }
      output.removeLast()
      result = output
    default: throw malformed
    }
    let actual = result.withUnsafeBufferPointer { crc32(0, $0.baseAddress, UInt32($0.count)) }
    guard actual == member.checksum else { throw malformed }
    return result
  }

  static func snappy(_ bytes: [UInt8]) throws -> [UInt8] {
    var cursor = Cursor(bytes: bytes)
    let count = try cursor.length()
    guard count <= limit else { throw malformed }
    var output: [UInt8] = []
    output.reserveCapacity(count)
    while !cursor.done {
      let tag = Int(try cursor.byte())
      let kind = tag & 3
      if kind == 0 {
        let marker = tag >> 2
        let length = marker < 60 ? marker + 1 : Int(try cursor.little(marker - 59)) + 1
        guard length <= count - output.count else { throw malformed }
        output.append(contentsOf: try cursor.take(length))
      } else {
        let copyCount = kind == 1 ? 4 + ((tag >> 2) & 7) : 1 + (tag >> 2)
        let distance = kind == 1
          ? ((tag & 0xe0) << 3) | Int(try cursor.byte())
          : Int(try cursor.little(kind == 2 ? 2 : 4))
        guard distance > 0, distance <= output.count, copyCount <= count - output.count else {
          throw malformed
        }
        for _ in 0..<copyCount { output.append(output[output.count - distance]) }
      }
    }
    guard output.count == count else { throw malformed }
    return output
  }

  struct Field {
    var number: UInt64?
    var bytes: ArraySlice<UInt8> = []
  }
  struct Fields {
    var parts: [UInt64: [Field]] = [:]
    func varint(_ index: UInt64) -> UInt64? { parts[index]?.first?.number }
    func text(_ index: UInt64) -> String? {
      parts[index]?.first.flatMap { String(bytes: $0.bytes, encoding: .utf8) }
    }
  }

  static func fields(_ bytes: ArraySlice<UInt8>) throws -> Fields {
    var cursor = Cursor(bytes: Array(bytes))
    var result = Fields()
    while !cursor.done {
      let tag = try cursor.varint()
      guard tag >> 3 > 0, tag >> 3 < 1 << 29 else { throw malformed }
      let field: Field
      switch tag & 7 {
      case 0: field = Field(number: try cursor.varint())
      case 1: field = Field(bytes: try cursor.take(8))
      case 2: field = Field(bytes: try cursor.take(cursor.length()))
      case 5: field = Field(bytes: try cursor.take(4))
      default: throw malformed
      }
      result.parts[tag >> 3, default: []].append(field)
    }
    return result
  }

  private struct Object {
    let type: UInt64
    let body: ArraySlice<UInt8>
  }
  private static func reference(_ field: Field) throws -> UInt64 {
    guard let id = try fields(field.bytes).varint(1) else { throw malformed }
    return id
  }
  private static func lookup(
    _ field: Field, type: UInt64, in objects: [UInt64: Object]
  ) throws -> Fields {
    guard let object = objects[try reference(field)], object.type == type else { throw malformed }
    return try fields(object.body)
  }

  private static func little(
    _ bytes: ArraySlice<UInt8>, at offset: Int, count: Int
  ) throws -> UInt64 {
    guard offset >= 0, count <= bytes.count - offset else { throw malformed }
    var value: UInt64 = 0
    for i in 0..<count { value |= UInt64(bytes[bytes.startIndex + offset + i]) << (8 * i) }
    return value
  }

  private struct Cursor {
    let bytes: [UInt8]
    var offset = 0
    var done: Bool { offset == bytes.count }

    mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
      guard count >= 0, count <= bytes.count - offset else { throw NumbersReader.malformed }
      let start = offset
      offset += count
      return bytes[start..<offset]
    }

    mutating func byte() throws -> UInt8 {
      let value = try take(1)
      return value[value.startIndex]
    }

    mutating func little(_ count: Int) throws -> UInt64 {
      let part = try take(count)
      return try NumbersReader.little(part, at: 0, count: count)
    }

    mutating func varint() throws -> UInt64 {
      var value: UInt64 = 0
      for shift in stride(from: 0, through: 63, by: 7) {
        let octet = try byte()
        if shift == 63, octet > 1 { throw NumbersReader.malformed }
        value |= UInt64(octet & 127) << shift
        if octet < 128 { return value }
      }
      throw NumbersReader.malformed
    }

    mutating func length() throws -> Int {
      guard let size = Int(exactly: try varint()) else { throw NumbersReader.malformed }
      return size
    }
  }
}
