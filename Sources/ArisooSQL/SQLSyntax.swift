import Foundation

import ArisooCore

struct SQLToken {
  enum Kind: Equatable {
    case word
    case identifier
    case string
    case symbol
    case comment
    case invalid
  }

  let kind: Kind
  let value: String
  let range: Range<String.Index>

  func isWord(_ word: String) -> Bool {
    kind == .word && value.uppercased() == word
  }

  func isSymbol(_ symbol: String) -> Bool {
    kind == .symbol && value == symbol
  }

  var isIdentifier: Bool { kind == .word || kind == .identifier }
}

enum SQLSyntax {
  static func tokens(
    _ text: String,
    includingComments: Bool = false,
    leadingCommentsOnly: Bool = false
  ) -> [SQLToken] {
    var tokens: [SQLToken] = []
    var index = text.startIndex
    while index < text.endIndex {
      let start = index
      let character = text[index]
      text.formIndex(after: &index)
      let next = index < text.endIndex ? text[index] : nil
      let kind: SQLToken.Kind
      var value: String?
      switch (character, next) {
      case ("-", "-"):
        while index < text.endIndex, !text[index].isNewline {
          text.formIndex(after: &index)
        }
        kind = .comment
      case ("/", "*"):
        text.formIndex(after: &index)
        var depth = 1
        while index < text.endIndex, depth > 0 {
          let current = text[index]
          text.formIndex(after: &index)
          guard index < text.endIndex else { break }
          switch (current, text[index]) {
          case ("/", "*"):
            depth += 1
            text.formIndex(after: &index)
          case ("*", "/"):
            depth -= 1
            text.formIndex(after: &index)
          default:
            break
          }
        }
        kind = depth == 0 ? .comment : .invalid
      case ("'", _), ("\"", _), ("`", _):
        let isEscapeString = character == "'" && tokens.last?.isWord("E") == true
          && tokens.last?.range.upperBound == start
        var decoded = String()
        var closed = false
        while index < text.endIndex {
          let current = text[index]
          text.formIndex(after: &index)
          if current == "\\", isEscapeString, index < text.endIndex {
            decoded.append(text[index])
            text.formIndex(after: &index)
            continue
          }
          if current == character {
            guard index < text.endIndex, text[index] == character else {
              closed = true
              break
            }
            text.formIndex(after: &index)
          }
          decoded.append(current)
        }
        kind = closed ? (character == "'" ? .string : .identifier) : .invalid
        value = decoded
      case ("$", _):
        let tagEnd = wordEnd(in: text, at: index)
        if tagEnd < text.endIndex, text[tagEnd] == "$" {
          let contentStart = text.index(after: tagEnd)
          let delimiter = text[start..<contentStart]
          if let end = text.range(of: delimiter, range: contentStart..<text.endIndex) {
            value = String(text[contentStart..<end.lowerBound])
            index = end.upperBound
            kind = .string
          } else {
            index = text.endIndex
            kind = .invalid
          }
        } else {
          kind = .symbol
        }
      case ("@", _):
        index = wordEnd(in: text, at: index)
        kind = .symbol
      case ("{", "{"):
        let nameEnd = wordEnd(in: text, at: text.index(after: index))
        if text[nameEnd...].hasPrefix("}}") {
          index = text.index(nameEnd, offsetBy: 2)
        }
        kind = .symbol
      case _ where character.isWhitespace || (start == text.startIndex && character == "\u{FEFF}"):
        continue
      case _ where isWordCharacter(character):
        index = wordEnd(in: text, at: index)
        kind = .word
      default:
        kind = .symbol
      }

      if leadingCommentsOnly, kind != .comment { break }
      if kind != .comment || includingComments {
        tokens.append(SQLToken(kind: kind, value: value ?? String(text[start..<index]),
                               range: start..<index))
      }
    }
    return tokens
  }

  static func commaSeparated(_ tokens: ArraySlice<SQLToken>) -> [ArraySlice<SQLToken>] {
    guard !tokens.isEmpty else { return [] }
    var start = tokens.startIndex
    var depth = 0
    var parts: [ArraySlice<SQLToken>] = []
    for index in tokens.indices {
      let token = tokens[index]
      if token.isSymbol(","), depth == 0 {
        parts.append(tokens[start..<index])
        start = index + 1
      } else if token.isSymbol("(") || token.isSymbol("[") || token.isSymbol("{") {
        depth += 1
      } else if token.isSymbol(")") || token.isSymbol("]") || token.isSymbol("}") {
        depth -= 1
      }
    }
    if start < tokens.endIndex { parts.append(tokens[start...]) }
    return parts
  }

  static func closingParenthesis(in tokens: [SQLToken], at opening: Int) -> Int? {
    guard tokens.indices.contains(opening), tokens[opening].isSymbol("(") else { return nil }
    var depth = 0
    for index in opening..<tokens.count {
      let token = tokens[index]
      if token.isSymbol("(") { depth += 1 }
      if token.isSymbol(")") {
        depth -= 1
        if depth == 0 { return index }
      }
    }
    return nil
  }

  static func replacing(_ substitutions: [String: String], in text: String) -> String {
    var result = String()
    var start = text.startIndex
    for token in tokens(text) where token.kind == .symbol {
      guard let replacement = substitutions[token.value.lowercased()] else { continue }
      result += text[start..<token.range.lowerBound]
      result += replacement
      start = token.range.upperBound
    }
    result += text[start...]
    return result
  }

  static func identifier(_ value: String) throws -> String {
    guard !value.isEmpty, !value.contains("\0") else {
      throw ArisooError.invalidConfig("Invalid empty SQL identifier or NUL character.")
    }
    return "\"\(value.replacing("\"", with: "\"\""))\""
  }

  static func qualifiedName(_ name: String) throws -> [String] {
    let parts = name.split(separator: ".", omittingEmptySubsequences: false)
    guard (1...3).contains(parts.count),
      parts.allSatisfy({ $0.wholeMatch(of: /^[a-zA-Z_][a-zA-Z0-9_]*$/) != nil })
    else {
      throw ArisooError.invalidConfig("Invalid qualified SQL name '\(name)'.")
    }
    return parts.map(String.init)
  }

  static func modelParts(_ name: String, catalogPrefix: String?) throws -> [String] {
    var parts = try qualifiedName(name)
    if parts.count == 1 { parts.insert("main", at: 0) }
    if let prefix = catalogPrefix, !prefix.isEmpty {
      let catalog = prefix.hasSuffix(".") ? String(prefix.dropLast()) : prefix
      guard try qualifiedName(catalog).count == 1, parts.count < 3
        || parts.first?.lowercased() == catalog.lowercased()
      else { throw ArisooError.invalidConfig("Invalid catalog prefix for '\(name)'.") }
      if parts.count == 2 { parts.insert(catalog, at: 0) }
    }
    return parts
  }

  static func readQuery(_ text: String) throws -> String {
    let tokens = tokens(text)
    guard !text.utf8.contains(0), !tokens.contains(where: { $0.kind == .invalid }),
      let first = tokens.first, ["SELECT", "WITH", "FROM", "VALUES"].contains(where: first.isWord)
    else { throw ArisooError.invalidSQL("Expected one read-only model or audit query.") }

    var parentheses = 0
    var statement: String?
    var hasQuery = !first.isWord("WITH")
    for (index, token) in tokens.enumerated() {
      if token.isSymbol("(") { parentheses += 1 }
      if token.isSymbol(")") { parentheses -= 1 }
      if parentheses == 0, !hasQuery,
        ["INSERT", "UPDATE", "DELETE", "MERGE", "COPY", "CALL", "CREATE"].contains(where: token.isWord)
      {
        throw ArisooError.invalidSQL("A model or audit CTE must lead to a read-only query.")
      }
      if parentheses == 0, ["SELECT", "FROM", "VALUES"].contains(where: token.isWord) {
        hasQuery = true
      }
      if token.isSymbol(";") {
        guard index == tokens.count - 1, parentheses == 0 else {
          throw ArisooError.invalidSQL("Model and audit files must contain a single statement.")
        }
        statement = String(text[..<token.range.lowerBound])
      }
      guard parentheses >= 0 else { throw ArisooError.invalidSQL("Unmatched SQL parenthesis.") }
    }
    guard parentheses == 0, hasQuery else {
      throw ArisooError.invalidSQL("Expected a complete query in model or audit body.")
    }
    return trimmedSQL(statement ?? text)
  }

  static func literal(_ value: String) -> String {
    "'\(value.replacing("'", with: "''"))'"
  }

  private static func isWordCharacter(_ character: Character) -> Bool {
    character.isLetter || character.isNumber || character == "_"
  }

  private static func wordEnd(in text: String, at start: String.Index) -> String.Index {
    var end = start
    while end < text.endIndex, isWordCharacter(text[end]) {
      text.formIndex(after: &end)
    }
    return end
  }
}

func sqlFiles(in directory: URL) throws -> [URL] {
  var isDirectory: ObjCBool = false
  guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
    isDirectory.boolValue
  else { throw ArisooError.notFound("SQL directory '\(directory.path)'.") }

  var pending = [directory]
  var files: [URL] = []
  while let current = pending.popLast() {
    let entries = try FileManager.default.contentsOfDirectory(
      at: current,
      includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
      options: [.skipsHiddenFiles]
    )
    for entry in entries {
      let attributes = try entry.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
      if attributes.isDirectory == true {
        pending.append(entry)
      } else if attributes.isRegularFile == true, entry.pathExtension.lowercased() == "sql" {
        files.append(entry)
      }
    }
  }
  return files.sorted { $0.path < $1.path }
}

func trimmedSQL(_ text: String) -> String {
  text.trimmingCharacters(in: .whitespacesAndNewlines)
}
