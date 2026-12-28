import ArisooCore
import CoreGraphics
import CoreML
import CryptoKit
import Foundation
import ImageIO
import PDFKit
import Vision

/// Extracts document text and records a streaming SHA-256 digest of the evidence.
public enum DocumentExtractor {
  public struct Document: Sendable {
    public let digest: String
    public let kind: String
    public let chunks: [String]
  }

  /// Hashes a file without loading it into memory.
  public static func digest(of url: URL) throws -> String {
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    var digest = SHA256()
    while let data = try file.read(upToCount: 256 * 1024), !data.isEmpty {
      try Task.checkCancellation()
      digest.update(data: data)
    }
    return digest.finalize().map { String(format: "%02x", $0) }.joined()
  }

  public static func extract(_ url: URL) throws -> Document {
    let identity = try digest(of: url)
    let kind: String
    let pages: [String]
    switch url.pathExtension.lowercased() {
    case "xml":
      let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      guard (1...(16 * 1024 * 1024)).contains(size) else {
        throw ArisooError.invalidData("Document XML exceeds its size limit.")
      }
      let data = try Data(contentsOf: url)
      let encodings: [String.Encoding] = [
        .utf8, .utf16LittleEndian, .utf16BigEndian, .utf32LittleEndian, .utf32BigEndian,
      ]
      guard !encodings.contains(where: {
        "<!DOCTYPE".data(using: $0).map { data.range(of: $0) != nil } ?? false
      }) else { throw ArisooError.invalidData("Document XML cannot contain a DTD.") }
      let reader = XMLText()
      let parser = XMLParser(data: data)
      parser.delegate = reader
      parser.shouldProcessNamespaces = true
      parser.shouldResolveExternalEntities = false
      parser.externalEntityResolvingPolicy = .never
      guard parser.parse(), !reader.rejected, let type = reader.kind else {
        throw ArisooError.invalidData("Invalid or unsupported document XML.")
      }
      kind = type
      pages = [reader.text]
    case "pdf":
      kind = "pdf"
      guard let pdf = PDFDocument(url: url), !pdf.isLocked, (1...500).contains(pdf.pageCount) else {
        throw ArisooError.invalidData("Unreadable PDF or page limit exceeded.")
      }
      pages = try (0..<pdf.pageCount).map { index in
        try Task.checkCancellation()
        return try autoreleasepool {
          guard let page = pdf.page(at: index) else {
            throw ArisooError.invalidData("Cannot read PDF page.")
          }
          let text = page.string ?? ""
          return usable(text) ? text : try recognize(page)
        }
      }
    case "numbers":
      kind = "numbers"
      pages = try NumbersReader.read(url).map { sheet in
        ([sheet.name] + sheet.rows.map { $0.map { $0 ?? "" }.joined(separator: "\t") })
          .joined(separator: "\n")
      }
    default:
      throw ArisooError.invalidData("Expected a PDF, .numbers or supported XML document.")
    }
    guard try digest(of: url) == identity else {
      throw ArisooError.invalidData("Document changed during extraction.")
    }

    var chunks: [String] = []
    var length = 0
    for page in pages {
      length += page.utf8.count
      guard length <= 16 * 1024 * 1024 else {
        throw ArisooError.invalidData("Document text limit exceeded.")
      }
      var index = page.startIndex
      while index < page.endIndex {
        let end = page.index(index, offsetBy: 1024, limitedBy: page.endIndex) ?? page.endIndex
        let text = page[index..<end].trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { chunks.append(text) }
        index = end
      }
    }
    guard !chunks.isEmpty else { throw ArisooError.invalidData("No document text was extracted.") }
    return Document(digest: identity, kind: kind, chunks: chunks)
  }

  /// Extracts SHA-256 digest, dimensions, MIME type, and Apple Vision OCR text from an image.
  /// Photos containing no recognizable text return `ocrText: ""`.
  public static func extractImage(_ url: URL) throws -> (
    digest: String, kind: String, ocrText: String, mimeType: String, width: Int?, height: Int?
  ) {
    let ext = url.pathExtension.lowercased()
    let mimeType: String
    switch ext {
    case "jpg", "jpeg": mimeType = "image/jpeg"
    case "png": mimeType = "image/png"
    case "heic": mimeType = "image/heic"
    case "heif": mimeType = "image/heif"
    case "webp": mimeType = "image/webp"
    default:
      throw ArisooError.invalidData("Unsupported image extension '.\(ext)'.")
    }

    let identity = try digest(of: url)
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else {
      throw ArisooError.invalidData("Unreadable image file.")
    }
    let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
    let width = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue
    let height = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue

    let cgImage: CGImage
    let thumbOpts: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: 2400,
      kCGImageSourceShouldCacheImmediately: true,
    ]
    if let rendered = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) {
      cgImage = rendered
    } else if let direct = CGImageSourceCreateImageAtIndex(src, 0, nil) {
      cgImage = direct
    } else {
      throw ArisooError.invalidData("Unable to decode image for OCR.")
    }

    let ocrText = try recognizeImage(cgImage)
    guard try digest(of: url) == identity else {
      throw ArisooError.invalidData("Image changed during extraction.")
    }
    return (
      digest: identity,
      kind: "image",
      ocrText: ocrText,
      mimeType: mimeType,
      width: width,
      height: height
    )
  }

  private static func recognizeImage(_ image: CGImage) throws -> String {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    let supported = try request.supportedRecognitionLanguages()
    request.recognitionLanguages = ["en-US", "ru-RU"].filter(supported.contains)
    for (stage, devices) in try request.supportedComputeStageDevices {
      if let neuralEngine = devices.first(where: { device in
        if case .neuralEngine = device { return true }
        return false
      }) {
        request.setComputeDevice(neuralEngine, for: stage)
      }
    }
    try VNImageRequestHandler(cgImage: image).perform([request])
    return (request.results ?? [])
      .compactMap { $0.topCandidates(1).first?.string }
      .joined(separator: "\n")
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func usable(_ text: String) -> Bool {
    let scalars = text.unicodeScalars
    guard !scalars.isEmpty else { return false }
    let letters = scalars.count { CharacterSet.alphanumerics.contains($0) }
    let invalid = scalars.count { $0.value == 0xfffd || $0.properties.generalCategory == .privateUse }
    return letters >= 8 && invalid * 10 < letters
  }

  private static func recognize(_ page: PDFPage) throws -> String {
    let bounds = page.bounds(for: .mediaBox)
    guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0,
      let pdf = page.pageRef
    else { throw ArisooError.invalidData("Invalid PDF page geometry.") }
    let scale = min(3, 2400 / max(bounds.width, bounds.height))
    let width = max(1, Int((bounds.width * scale).rounded(.up)))
    let height = max(1, Int((bounds.height * scale).rounded(.up)))
    guard let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw ArisooError.executionFailed("Cannot rasterize PDF page.") }
    let raster = CGRect(x: 0, y: 0, width: width, height: height)
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(raster)
    context.concatenate(pdf.getDrawingTransform(.mediaBox, rect: raster, rotate: 0, preserveAspectRatio: true))
    context.drawPDFPage(pdf)
    guard let image = context.makeImage() else {
      throw ArisooError.executionFailed("Cannot rasterize PDF page.")
    }
    return try recognizeImage(image)
  }

  private final class XMLText: NSObject, XMLParserDelegate {
    private(set) var text = ""
    private(set) var kind: String?
    private(set) var rejected = false
    private var depth = 0
    private var size = 0

    func parser(
      _ parser: XMLParser, didStartElement localName: String, namespaceURI: String?,
      qualifiedName: String?, attributes: [String: String]
    ) {
      if depth == 0 {
        switch (localName, namespaceURI ?? "") {
        case ("ClinicalDocument", "urn:hl7-org:v3"): kind = "hl7_cda_r2"
        case ("employment-event", _), ("EmploymentEvent", _), ("employmentEvent", _):
          kind = "employment_event"
        default: reject(parser)
        }
      }
      depth += 1
      if depth > 128 { reject(parser) }
      append("\n", parser)
      if kind == "employment_event" {
        append(localName + " " + attributes.sorted { $0.key < $1.key }.map {
          $0.key + "=" + $0.value
        }.joined(separator: " "), parser)
      } else if let code = attributes["displayName"] ?? attributes["value"] ?? attributes["code"] {
        append(code + " ", parser)
      }
    }

    func parser(
      _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
      qualifiedName: String?
    ) {
      depth -= 1
      if elementName != "content" { append("\n", parser) }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
      append(string, parser)
    }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
      append(String(decoding: data, as: UTF8.self), parser)
    }

    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) {
      reject(parser)
    }

    func parser(
      _ parser: XMLParser, foundExternalEntityDeclarationWithName name: String,
      publicID: String?, systemID: String?
    ) {
      reject(parser)
    }

    private func append(_ value: String, _ parser: XMLParser) {
      size += value.utf8.count
      guard size <= 16 * 1024 * 1024 else {
        reject(parser)
        return
      }
      text.append(value)
    }

    private func reject(_ parser: XMLParser) {
      rejected = true
      parser.abortParsing()
    }
  }
}
