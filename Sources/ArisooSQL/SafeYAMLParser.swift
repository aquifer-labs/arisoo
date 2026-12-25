import ArisooCore
import Foundation

/// Zero-dependency, fail-closed YAML 1.2 subset parser for Ossie semantic manifests.
///
/// Supports block mappings, block sequences, simple flow collections (`[]`, `{}`),
/// single/double-quoted scalars, literal (`|`) and folded (`>`) block scalars,
/// comments, and standard JSON scalar types. Rejects anchors (`&`), aliases (`*`),
/// tags (`!`), merge keys (`<<`), multi-document streams, tabs for indentation,
/// and duplicate mapping keys to prevent YAML bombs and ambiguous deserialization.
public enum SafeYAMLParser {
  public struct Limits: Sendable {
    public let maxBytes: Int
    public let maxDepth: Int
    public let maxNodes: Int
    public let maxLines: Int

    public init(
      maxBytes: Int = 1024 * 1024,
      maxDepth: Int = 32,
      maxNodes: Int = 10_000,
      maxLines: Int = 20_000
    ) {
      self.maxBytes = maxBytes
      self.maxDepth = maxDepth
      self.maxNodes = maxNodes
      self.maxLines = maxLines
    }
  }

  public static func parse(_ text: String, limits: Limits = Limits()) throws -> JSONValue {
    guard text.utf8.count <= limits.maxBytes else {
      throw ArisooError.invalidConfig("YAML manifest exceeds maximum size limit.")
    }
    guard !text.utf8.contains(0) else {
      throw ArisooError.invalidConfig("YAML manifest contains NUL byte.")
    }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
      if let decoded = try? JSONDecoder().decode(JSONValue.self, from: Data(trimmed.utf8)) {
        return decoded
      }
    }
    let normalized = text
      .replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
    let rawLines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    guard rawLines.count <= limits.maxLines else {
      throw ArisooError.invalidConfig("YAML manifest exceeds maximum line limit.")
    }

    var state = ParserState(lines: rawLines, limits: limits)
    state.skipBlankAndComments()
    guard state.index < state.lines.count else {
      throw ArisooError.invalidConfig("YAML manifest is empty.")
    }

    if state.trimmedLine(at: state.index) == "---" {
      state.index += 1
      state.skipBlankAndComments()
    }
    guard state.index < state.lines.count else {
      throw ArisooError.invalidConfig("YAML manifest has no document content.")
    }

    let rootIndent = try state.indentWidth(of: state.lines[state.index], lineNumber: state.index + 1)
    let value = try state.parseNode(minIndent: rootIndent, depth: 0)
    state.skipBlankAndComments()
    if state.index < state.lines.count {
      let leftover = state.trimmedLine(at: state.index)
      if leftover == "---" || leftover == "..." {
        throw ArisooError.invalidConfig("Multi-document YAML streams are not permitted.")
      }
      throw ArisooError.invalidConfig("Unexpected trailing YAML content at line \(state.index + 1).")
    }
    return value
  }

  public static func parse(data: Data, limits: Limits = Limits()) throws -> JSONValue {
    guard data.count <= limits.maxBytes else {
      throw ArisooError.invalidConfig("YAML manifest exceeds maximum size limit.")
    }
    guard let text = String(data: data, encoding: .utf8) else {
      throw ArisooError.invalidConfig("YAML manifest must be valid UTF-8.")
    }
    return try parse(text, limits: limits)
  }
}

private struct ParserState {
  let lines: [String]
  let limits: SafeYAMLParser.Limits
  var index: Int = 0
  var nodeCount: Int = 0

  mutating func countNode() throws {
    nodeCount += 1
    if nodeCount > limits.maxNodes {
      throw ArisooError.invalidConfig("YAML manifest exceeds maximum node count.")
    }
  }

  func checkDepth(_ depth: Int) throws {
    if depth > limits.maxDepth {
      throw ArisooError.invalidConfig("YAML manifest exceeds maximum nesting depth.")
    }
  }

  func isBlankOrComment(_ line: String) -> Bool {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    return trimmed.isEmpty || trimmed.hasPrefix("#")
  }

  func trimmedLine(at idx: Int) -> String {
    stripComment(lines[idx]).trimmingCharacters(in: .whitespaces)
  }

  mutating func skipBlankAndComments() {
    while index < lines.count, isBlankOrComment(lines[index]) {
      index += 1
    }
  }

  func indentWidth(of line: String, lineNumber: Int) throws -> Int {
    var count = 0
    for ch in line {
      if ch == " " {
        count += 1
      } else if ch == "\t" {
        throw ArisooError.invalidConfig("Tab indentation is not permitted in YAML (line \(lineNumber)).")
      } else {
        break
      }
    }
    return count
  }

  func rejectUnsafePrefix(_ content: String, lineNumber: Int) throws {
    if content == "---" || content == "..." {
      throw ArisooError.invalidConfig("Multi-document YAML marker not permitted at line \(lineNumber).")
    }
    guard let first = content.first else { return }
    if first == "&" {
      throw ArisooError.invalidConfig("YAML anchors are forbidden (line \(lineNumber)).")
    }
    if first == "*" {
      throw ArisooError.invalidConfig("YAML aliases are forbidden (line \(lineNumber)).")
    }
    if first == "!" {
      throw ArisooError.invalidConfig("YAML tags are forbidden (line \(lineNumber)).")
    }
  }

  func stripComment(_ raw: String) -> String {
    var inSingle = false
    var inDouble = false
    var escaped = false
    let chars = Array(raw)
    var i = 0
    while i < chars.count {
      let c = chars[i]
      if escaped {
        escaped = false
        i += 1
        continue
      }
      if inDouble {
        if c == "\\" {
          escaped = true
        } else if c == "\"" {
          inDouble = false
        }
      } else if inSingle {
        if c == "'" {
          if i + 1 < chars.count, chars[i + 1] == "'" {
            i += 2
            continue
          }
          inSingle = false
        }
      } else {
        if c == "\"" {
          inDouble = true
        } else if c == "'" {
          inSingle = true
        } else if c == "#" {
          if i == 0 || chars[i - 1] == " " || chars[i - 1] == "\t" {
            return String(chars[0..<i])
          }
        }
      }
      i += 1
    }
    return raw
  }

  mutating func parseNode(minIndent: Int, depth: Int) throws -> JSONValue {
    try checkDepth(depth)
    skipBlankAndComments()
    guard index < lines.count else {
      throw ArisooError.invalidConfig("Unexpected end of YAML document.")
    }
    let line = lines[index]
    let lineNo = index + 1
    let indent = try indentWidth(of: line, lineNumber: lineNo)
    guard indent >= minIndent else {
      throw ArisooError.invalidConfig("Invalid YAML indentation at line \(lineNo).")
    }
    let content = stripComment(line).dropFirst(indent).trimmingCharacters(in: .whitespaces)
    try rejectUnsafePrefix(content, lineNumber: lineNo)

    if isSequenceItem(content) {
      return try parseSequence(indent: indent, depth: depth)
    }
    if let _ = splitMappingEntry(content) {
      return try parseMapping(indent: indent, depth: depth)
    }
    index += 1
    return try parseInlineValue(content, lineNumber: lineNo, depth: depth)
  }

  func isSequenceItem(_ content: String) -> Bool {
    content == "-" || content.hasPrefix("- ")
  }

  mutating func parseSequence(indent: Int, depth: Int) throws -> JSONValue {
    try checkDepth(depth)
    try countNode()
    var items: [JSONValue] = []
    while index < lines.count {
      skipBlankAndComments()
      guard index < lines.count else { break }
      let line = lines[index]
      let lineNo = index + 1
      let lineIndent = try indentWidth(of: line, lineNumber: lineNo)
      if lineIndent < indent { break }
      if lineIndent > indent {
        throw ArisooError.invalidConfig("Unexpected indentation inside YAML sequence at line \(lineNo).")
      }
      let content = stripComment(line).dropFirst(lineIndent).trimmingCharacters(in: .whitespaces)
      guard isSequenceItem(content) else { break }

      let afterDash: String
      if content == "-" {
        afterDash = ""
      } else {
        afterDash = content.dropFirst(2).trimmingCharacters(in: .whitespaces)
      }

      if afterDash.isEmpty {
        index += 1
        skipBlankAndComments()
        if index < lines.count {
          let nextIndent = try indentWidth(of: lines[index], lineNumber: index + 1)
          if nextIndent > indent {
            items.append(try parseNode(minIndent: nextIndent, depth: depth + 1))
          } else {
            try countNode()
            items.append(.null)
          }
        } else {
          try countNode()
          items.append(.null)
        }
        continue
      }

      try rejectUnsafePrefix(afterDash, lineNumber: lineNo)
      if isBlockScalarHeader(afterDash) {
        index += 1
        let block = try parseBlockScalar(header: afterDash, parentIndent: indent, lineNumber: lineNo)
        try countNode()
        items.append(.string(block))
        continue
      }
      if let (key, rawVal) = splitMappingEntry(afterDash) {
        let entryIndent = indent + content.distance(
          from: content.startIndex,
          to: content.range(of: afterDash)?.lowerBound ?? content.index(content.startIndex, offsetBy: 2)
        )
        let firstMap = try parseInlineMappingEntryAndContinuation(
          firstKey: key, firstRawVal: rawVal, entryIndent: entryIndent, lineNumber: lineNo, depth: depth + 1)
        items.append(firstMap)
        continue
      }
      index += 1
      items.append(try parseInlineValue(afterDash, lineNumber: lineNo, depth: depth + 1))
    }
    return .array(items)
  }

  mutating func parseInlineMappingEntryAndContinuation(
    firstKey: String, firstRawVal: String, entryIndent: Int, lineNumber: Int, depth: Int
  ) throws -> JSONValue {
    try checkDepth(depth)
    try countNode()
    var map: [String: JSONValue] = [:]
    let decodedKey = try parseMappingKey(firstKey, lineNumber: lineNumber)
    if decodedKey == "<<" {
      throw ArisooError.invalidConfig("YAML merge keys are forbidden (line \(lineNumber)).")
    }
    index += 1
    let val = try parseMappingValue(
      rawVal: firstRawVal, parentIndent: entryIndent, lineNumber: lineNumber, depth: depth + 1)
    map[decodedKey] = val

    while index < lines.count {
      skipBlankAndComments()
      guard index < lines.count else { break }
      let line = lines[index]
      let nextLineNo = index + 1
      let lineIndent = try indentWidth(of: line, lineNumber: nextLineNo)
      if lineIndent < entryIndent { break }
      if lineIndent > entryIndent {
        throw ArisooError.invalidConfig("Unexpected indentation inside YAML mapping at line \(nextLineNo).")
      }
      let content = stripComment(line).dropFirst(lineIndent).trimmingCharacters(in: .whitespaces)
      try rejectUnsafePrefix(content, lineNumber: nextLineNo)
      guard let (k, rv) = splitMappingEntry(content) else {
        throw ArisooError.invalidConfig("Expected YAML mapping entry at line \(nextLineNo).")
      }
      let key = try parseMappingKey(k, lineNumber: nextLineNo)
      if key == "<<" {
        throw ArisooError.invalidConfig("YAML merge keys are forbidden (line \(nextLineNo)).")
      }
      guard map[key] == nil else {
        throw ArisooError.invalidConfig("Duplicate YAML mapping key '\(key)' at line \(nextLineNo).")
      }
      index += 1
      map[key] = try parseMappingValue(
        rawVal: rv, parentIndent: entryIndent, lineNumber: nextLineNo, depth: depth + 1)
    }
    return .object(map)
  }

  mutating func parseMapping(indent: Int, depth: Int) throws -> JSONValue {
    try checkDepth(depth)
    try countNode()
    var map: [String: JSONValue] = [:]
    while index < lines.count {
      skipBlankAndComments()
      guard index < lines.count else { break }
      let line = lines[index]
      let lineNo = index + 1
      let lineIndent = try indentWidth(of: line, lineNumber: lineNo)
      if lineIndent < indent { break }
      if lineIndent > indent {
        throw ArisooError.invalidConfig("Unexpected indentation inside YAML mapping at line \(lineNo).")
      }
      let content = stripComment(line).dropFirst(lineIndent).trimmingCharacters(in: .whitespaces)
      try rejectUnsafePrefix(content, lineNumber: lineNo)
      if isSequenceItem(content) { break }
      guard let (rawKey, rawVal) = splitMappingEntry(content) else {
        throw ArisooError.invalidConfig("Expected YAML mapping entry at line \(lineNo).")
      }
      let key = try parseMappingKey(rawKey, lineNumber: lineNo)
      if key == "<<" {
        throw ArisooError.invalidConfig("YAML merge keys are forbidden (line \(lineNo)).")
      }
      guard map[key] == nil else {
        throw ArisooError.invalidConfig("Duplicate YAML mapping key '\(key)' at line \(lineNo).")
      }
      index += 1
      map[key] = try parseMappingValue(
        rawVal: rawVal, parentIndent: indent, lineNumber: lineNo, depth: depth + 1)
    }
    return .object(map)
  }

  mutating func parseMappingValue(
    rawVal: String, parentIndent: Int, lineNumber: Int, depth: Int
  ) throws -> JSONValue {
    let trimmed = rawVal.trimmingCharacters(in: .whitespaces)
    if trimmed.isEmpty {
      skipBlankAndComments()
      guard index < lines.count else {
        try countNode()
        return .null
      }
      let nextIndent = try indentWidth(of: lines[index], lineNumber: index + 1)
      let nextContent = stripComment(lines[index]).dropFirst(nextIndent).trimmingCharacters(in: .whitespaces)
      if nextIndent > parentIndent {
        return try parseNode(minIndent: nextIndent, depth: depth)
      }
      if nextIndent == parentIndent, isSequenceItem(nextContent) {
        return try parseSequence(indent: nextIndent, depth: depth)
      }
      try countNode()
      return .null
    }
    try rejectUnsafePrefix(trimmed, lineNumber: lineNumber)
    if isBlockScalarHeader(trimmed) {
      let block = try parseBlockScalar(header: trimmed, parentIndent: parentIndent, lineNumber: lineNumber)
      try countNode()
      return .string(block)
    }
    return try parseInlineValue(trimmed, lineNumber: lineNumber, depth: depth)
  }

  func isBlockScalarHeader(_ text: String) -> Bool {
    text == "|" || text == "|-" || text == "|+" || text == ">" || text == ">-" || text == ">+"
  }

  mutating func parseBlockScalar(header: String, parentIndent: Int, lineNumber: Int) throws -> String {
    let folded = header.hasPrefix(">")
    let chomp: Character? = header.count > 1 ? header.last : nil
    var contentIndent: Int?
    var collected: [String] = []
    var trailingBlankCount = 0

    while index < lines.count {
      let raw = lines[index]
      if raw.trimmingCharacters(in: .whitespaces).isEmpty {
        if contentIndent != nil {
          collected.append("")
          trailingBlankCount += 1
        }
        index += 1
        continue
      }
      let lineIndent = try indentWidth(of: raw, lineNumber: index + 1)
      if lineIndent <= parentIndent {
        break
      }
      if contentIndent == nil {
        contentIndent = lineIndent
      }
      guard let baseIndent = contentIndent, lineIndent >= baseIndent else {
        throw ArisooError.invalidConfig("Inconsistent YAML block scalar indentation at line \(index + 1).")
      }
      collected.append(String(raw.dropFirst(baseIndent)))
      trailingBlankCount = 0
      index += 1
    }

    while trailingBlankCount > 0, !collected.isEmpty {
      collected.removeLast()
      trailingBlankCount -= 1
    }

    var body: String
    if folded {
      var parts: [String] = []
      var paragraph: [String] = []
      for line in collected {
        if line.isEmpty {
          if !paragraph.isEmpty {
            parts.append(paragraph.joined(separator: " "))
            paragraph.removeAll()
          }
          parts.append("")
        } else {
          paragraph.append(line)
        }
      }
      if !paragraph.isEmpty {
        parts.append(paragraph.joined(separator: " "))
      }
      body = parts.joined(separator: "\n")
    } else {
      body = collected.joined(separator: "\n")
    }

    if chomp == "-" {
      return body
    } else if chomp == "+" {
      return body + "\n"
    } else {
      return body.isEmpty ? "" : body + "\n"
    }
  }

  func splitMappingEntry(_ content: String) -> (String, String)? {
    var inSingle = false
    var inDouble = false
    var escaped = false
    let chars = Array(content)
    var i = 0
    while i < chars.count {
      let c = chars[i]
      if escaped {
        escaped = false
        i += 1
        continue
      }
      if inDouble {
        if c == "\\" { escaped = true } else if c == "\"" { inDouble = false }
      } else if inSingle {
        if c == "'" {
          if i + 1 < chars.count, chars[i + 1] == "'" {
            i += 2
            continue
          }
          inSingle = false
        }
      } else {
        if c == "\"" {
          inDouble = true
        } else if c == "'" {
          inSingle = true
        } else if c == "[" || c == "{" {
          return nil
        } else if c == ":" {
          if i + 1 == chars.count || chars[i + 1] == " " || chars[i + 1] == "\t" {
            let key = String(chars[0..<i]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { return nil }
            let val = i + 1 < chars.count ? String(chars[(i + 1)...]) : ""
            return (key, val)
          }
        }
      }
      i += 1
    }
    return nil
  }

  func parseMappingKey(_ raw: String, lineNumber: Int) throws -> String {
    if raw.hasPrefix("\"") && raw.hasSuffix("\"") && raw.count >= 2 {
      return try parseDoubleQuoted(raw, lineNumber: lineNumber)
    }
    if raw.hasPrefix("'") && raw.hasSuffix("'") && raw.count >= 2 {
      return try parseSingleQuoted(raw, lineNumber: lineNumber)
    }
    try rejectUnsafePrefix(raw, lineNumber: lineNumber)
    return raw
  }

  mutating func parseInlineValue(_ raw: String, lineNumber: Int, depth: Int) throws -> JSONValue {
    try checkDepth(depth)
    if raw.hasPrefix("[") && raw.hasSuffix("]") {
      return try parseFlowSequence(raw, lineNumber: lineNumber, depth: depth)
    }
    if raw.hasPrefix("{") && raw.hasSuffix("}") {
      return try parseFlowMapping(raw, lineNumber: lineNumber, depth: depth)
    }
    try countNode()
    return try parseScalar(raw, lineNumber: lineNumber)
  }

  mutating func parseFlowSequence(_ raw: String, lineNumber: Int, depth: Int) throws -> JSONValue {
    try checkDepth(depth)
    try countNode()
    let inner = raw.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
    if inner.isEmpty { return .array([]) }
    let parts = try splitTopLevel(inner, delimiter: ",", lineNumber: lineNumber)
    var items: [JSONValue] = []
    for part in parts {
      let trimmed = part.trimmingCharacters(in: .whitespaces)
      guard !trimmed.isEmpty else {
        throw ArisooError.invalidConfig("Empty element in YAML flow sequence at line \(lineNumber).")
      }
      try rejectUnsafePrefix(trimmed, lineNumber: lineNumber)
      items.append(try parseInlineValue(trimmed, lineNumber: lineNumber, depth: depth + 1))
    }
    return .array(items)
  }

  mutating func parseFlowMapping(_ raw: String, lineNumber: Int, depth: Int) throws -> JSONValue {
    try checkDepth(depth)
    try countNode()
    let inner = raw.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
    if inner.isEmpty { return .object([:]) }
    let parts = try splitTopLevel(inner, delimiter: ",", lineNumber: lineNumber)
    var map: [String: JSONValue] = [:]
    for part in parts {
      let trimmed = part.trimmingCharacters(in: .whitespaces)
      guard let (rawKey, rawVal) = splitMappingEntry(trimmed) else {
        throw ArisooError.invalidConfig("Invalid entry in YAML flow mapping at line \(lineNumber).")
      }
      let key = try parseMappingKey(rawKey, lineNumber: lineNumber)
      if key == "<<" {
        throw ArisooError.invalidConfig("YAML merge keys are forbidden (line \(lineNumber)).")
      }
      guard map[key] == nil else {
        throw ArisooError.invalidConfig("Duplicate YAML flow mapping key '\(key)' at line \(lineNumber).")
      }
      let valTrimmed = rawVal.trimmingCharacters(in: .whitespaces)
      try rejectUnsafePrefix(valTrimmed, lineNumber: lineNumber)
      map[key] = try parseInlineValue(valTrimmed, lineNumber: lineNumber, depth: depth + 1)
    }
    return .object(map)
  }

  func splitTopLevel(_ text: String, delimiter: Character, lineNumber: Int) throws -> [String] {
    var result: [String] = []
    var current = ""
    var inSingle = false
    var inDouble = false
    var escaped = false
    var bracketDepth = 0
    var braceDepth = 0
    for ch in text {
      if escaped {
        current.append(ch)
        escaped = false
        continue
      }
      if inDouble {
        current.append(ch)
        if ch == "\\" { escaped = true } else if ch == "\"" { inDouble = false }
        continue
      }
      if inSingle {
        current.append(ch)
        if ch == "'" { inSingle = false }
        continue
      }
      switch ch {
      case "\"": inDouble = true; current.append(ch)
      case "'": inSingle = true; current.append(ch)
      case "[": bracketDepth += 1; current.append(ch)
      case "]": bracketDepth -= 1; current.append(ch)
      case "{": braceDepth += 1; current.append(ch)
      case "}": braceDepth -= 1; current.append(ch)
      default:
        if ch == delimiter && bracketDepth == 0 && braceDepth == 0 {
          result.append(current)
          current = ""
        } else {
          current.append(ch)
        }
      }
    }
    if inSingle || inDouble || bracketDepth != 0 || braceDepth != 0 {
      throw ArisooError.invalidConfig("Unclosed quote or flow collection in YAML at line \(lineNumber).")
    }
    result.append(current)
    return result
  }

  func parseScalar(_ raw: String, lineNumber: Int) throws -> JSONValue {
    if raw.hasPrefix("\"") {
      return .string(try parseDoubleQuoted(raw, lineNumber: lineNumber))
    }
    if raw.hasPrefix("'") {
      return .string(try parseSingleQuoted(raw, lineNumber: lineNumber))
    }
    if raw.isEmpty || raw == "null" || raw == "NULL" || raw == "Null" || raw == "~" {
      return .null
    }
    if raw == "true" || raw == "True" || raw == "TRUE" {
      return .bool(true)
    }
    if raw == "false" || raw == "False" || raw == "FALSE" {
      return .bool(false)
    }
    if let intVal = Int64(raw), raw.wholeMatch(of: /-?[0-9]+/) != nil {
      return .integer(intVal)
    }
    if let dblVal = Double(raw), dblVal.isFinite,
      raw.wholeMatch(of: /-?[0-9]+(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?/) != nil
    {
      return .number(dblVal)
    }
    return .string(raw)
  }

  func parseDoubleQuoted(_ raw: String, lineNumber: Int) throws -> String {
    guard raw.count >= 2, raw.hasPrefix("\""), raw.hasSuffix("\"") else {
      throw ArisooError.invalidConfig("Unterminated double-quoted YAML string at line \(lineNumber).")
    }
    let chars = Array(raw.dropFirst().dropLast())
    var out = ""
    var i = 0
    while i < chars.count {
      let c = chars[i]
      if c == "\\" {
        i += 1
        guard i < chars.count else {
          throw ArisooError.invalidConfig("Incomplete escape in YAML string at line \(lineNumber).")
        }
        switch chars[i] {
        case "\"": out.append("\"")
        case "\\": out.append("\\")
        case "/": out.append("/")
        case "n": out.append("\n")
        case "r": out.append("\r")
        case "t": out.append("\t")
        case "0": throw ArisooError.invalidConfig("NUL escape is forbidden in YAML (line \(lineNumber)).")
        case "u":
          guard i + 4 < chars.count else {
            throw ArisooError.invalidConfig("Invalid unicode escape in YAML at line \(lineNumber).")
          }
          let hex = String(chars[(i + 1)...(i + 4)])
          guard let code = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(code) else {
            throw ArisooError.invalidConfig("Invalid unicode scalar in YAML at line \(lineNumber).")
          }
          out.append(Character(scalar))
          i += 4
        default:
          throw ArisooError.invalidConfig("Unsupported escape '\\\(chars[i])' in YAML at line \(lineNumber).")
        }
      } else {
        out.append(c)
      }
      i += 1
    }
    return out
  }

  func parseSingleQuoted(_ raw: String, lineNumber: Int) throws -> String {
    guard raw.count >= 2, raw.hasPrefix("'"), raw.hasSuffix("'") else {
      throw ArisooError.invalidConfig("Unterminated single-quoted YAML string at line \(lineNumber).")
    }
    let chars = Array(raw.dropFirst().dropLast())
    var out = ""
    var i = 0
    while i < chars.count {
      if chars[i] == "'" {
        guard i + 1 < chars.count, chars[i + 1] == "'" else {
          throw ArisooError.invalidConfig("Unescaped single quote in YAML string at line \(lineNumber).")
        }
        out.append("'")
        i += 2
      } else {
        out.append(chars[i])
        i += 1
      }
    }
    return out
  }
}
