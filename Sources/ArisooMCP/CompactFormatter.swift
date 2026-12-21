import ArisooCore
import Foundation

/// Wire names for compact query results.
public enum OutputFormat: String, Sendable, CaseIterable {
  case tsv
  case compactJSON = "compact_json"
  case markdown
}

/// Serializes a table with a hard UTF-8 byte limit.
public enum CompactFormatter {
  private static let hint = "Narrow with WHERE/GROUP BY/LIMIT or raise max_rows (cap 500)."

  /// Drops trailing rows that would exceed the limit. If the headers alone are too wide,
  /// returns truncation metadata with an empty table. Throws if that metadata cannot fit.
  public static func format(
    _ table: QueryTable,
    as format: OutputFormat = .tsv,
    maxBytes: Int = QueryBudget.mcpDefault.maxBytes
  ) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .withoutEscapingSlashes
    let names = table.columns.map(\.name)
    var header: String
    switch format {
    case .tsv:
      header = names.map(escapeTSV).joined(separator: "\t")
    case .markdown:
      header = markdownRow(names.map(escapeMarkdown))
        + "\n" + markdownRow(names.map { _ in "---" })
    case .compactJSON:
      let columns = String(decoding: try encoder.encode(names), as: UTF8.self)
      header = "{\"cols\":\(columns),\"rows\":["
    }

    var rows: [String] = []
    var length = header.utf8.count
    for row in table.rows {
      let serialized: String
      switch format {
      case .tsv:
        serialized = "\n" + row.map { escapeTSV($0.textRepresentation) }.joined(separator: "\t")
      case .markdown:
        serialized = "\n" + markdownRow(row.map { escapeMarkdown($0.textRepresentation) })
      case .compactJSON:
        let json = try encoder.encode(row.map(\.jsonValue))
        serialized = (rows.isEmpty ? "" : ",") + String(decoding: json, as: UTF8.self)
      }
      guard serialized.utf8.count <= maxBytes, length <= maxBytes - serialized.utf8.count else {
        break
      }
      rows.append(serialized)
      length += serialized.utf8.count
    }

    let elapsed = table.elapsedMs.isFinite ? table.elapsedMs : 0
    var footer = suffix(
      format, truncated: table.truncated || rows.count < table.rows.count,
      returned: rows.count, elapsed: elapsed, standalone: header.isEmpty
    )
    while !fits(length, footer, maxBytes), let last = rows.popLast() {
      length -= last.utf8.count
      footer = suffix(
        format, truncated: true, returned: rows.count, elapsed: elapsed, standalone: header.isEmpty
      )
    }
    if !fits(length, footer, maxBytes) {
      header = format == .compactJSON ? "{\"cols\":[],\"rows\":[" : ""
      length = header.utf8.count
      footer = suffix(
        format, truncated: true, returned: 0, elapsed: elapsed, standalone: header.isEmpty
      )
      guard fits(length, footer, maxBytes) else {
        throw ArisooError.invalidData("Output byte limit is too small for truncation metadata.")
      }
    }
    return header + rows.joined() + footer
  }

  private static func fits(_ length: Int, _ suffix: String, _ maxBytes: Int) -> Bool {
    suffix.utf8.count <= maxBytes && length <= maxBytes - suffix.utf8.count
  }

  private static func suffix(
    _ format: OutputFormat, truncated: Bool, returned: Int, elapsed: Double, standalone: Bool
  ) -> String {
    if format == .compactJSON {
      let meta = "],\"truncated\":\(truncated),\"returned\":\(returned),\"elapsed_ms\":\(elapsed)"
      return meta + (truncated ? ",\"hint\":\"\(hint)\"}" : "}")
    }
    guard truncated else { return "" }
    let meta = "truncated=true returned=\(returned) elapsed_ms=\(elapsed) hint=\"\(hint)\""
    return (standalone ? "" : "\n") + meta
  }

  private static func escapeTSV(_ value: String) -> String {
    value.replacingOccurrences(of: "\\", with: "\\\\", options: .literal)
      .replacingOccurrences(of: "\t", with: "\\t", options: .literal)
      .replacingOccurrences(of: "\r", with: "\\r", options: .literal)
      .replacingOccurrences(of: "\n", with: "\\n", options: .literal)
  }

  private static func escapeMarkdown(_ value: String) -> String {
    value.replacingOccurrences(of: "\\", with: "\\\\", options: .literal)
      .replacingOccurrences(of: "|", with: "\\|", options: .literal)
      .replacingOccurrences(of: "\r\n", with: "<br>", options: .literal)
      .replacingOccurrences(of: "\r", with: "<br>", options: .literal)
      .replacingOccurrences(of: "\n", with: "<br>", options: .literal)
  }

  private static func markdownRow(_ values: [String]) -> String {
    "| " + values.joined(separator: " | ") + " |"
  }
}
