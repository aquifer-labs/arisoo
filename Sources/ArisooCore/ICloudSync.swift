import Darwin
import Foundation

/// Native macOS additive iCloud Drive sync with APFS `SF_DATALESS` hydration and zero-`mmap` I/O.
public enum ICloudSync {
  public struct Options: Sendable, Equatable {
    public var from: String
    public var to: String
    public var includeGlobs: [String]
    public var excludeDirs: [String]
    public var hydrateTimeoutSeconds: Double

    public init(
      from: String,
      to: String,
      includeGlobs: [String] = [],
      excludeDirs: [String] = [],
      hydrateTimeoutSeconds: Double = 45
    ) {
      self.from = from
      self.to = to
      self.includeGlobs = includeGlobs
      self.excludeDirs = excludeDirs
      self.hydrateTimeoutSeconds = hydrateTimeoutSeconds
    }
  }

  public struct Report: Sendable, Equatable {
    public let copied: Int
    public let hydrated: Int
    public let skipped: Int
    public let copiedRelativePaths: [String]

    public init(copied: Int, hydrated: Int, skipped: Int, copiedRelativePaths: [String]) {
      self.copied = copied
      self.hydrated = hydrated
      self.skipped = skipped
      self.copiedRelativePaths = copiedRelativePaths
    }
  }

  /// Recursively hydrates evicted placeholders and atomically copies newer/missing files.
  /// Strictly additive: never deletes files from the destination directory.
  public static func sync(_ options: Options) throws -> Report {
    let fm = FileManager.default
    let srcRoot = URL(fileURLWithPath: options.from, isDirectory: true).standardizedFileURL
    let dstRoot = URL(fileURLWithPath: options.to, isDirectory: true).standardizedFileURL

    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: srcRoot.path, isDirectory: &isDir), isDir.boolValue else {
      throw ArisooError.executionFailed("Source directory not found: \(srcRoot.path)")
    }
    guard fm.fileExists(atPath: dstRoot.path, isDirectory: &isDir), isDir.boolValue else {
      throw ArisooError.executionFailed("Destination directory not found: \(dstRoot.path)")
    }

    let excludeSet = Set(options.excludeDirs)
    guard let enumerator = fm.enumerator(
      at: srcRoot,
      includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .ubiquitousItemDownloadingStatusKey],
      options: []
    ) else {
      throw ArisooError.executionFailed("Cannot enumerate source directory: \(srcRoot.path)")
    }

    var copied = 0
    var hydrated = 0
    var skipped = 0
    var copiedPaths: [String] = []
    var seq = 0
    let srcPrefix = srcRoot.path.hasSuffix("/") ? srcRoot.path : srcRoot.path + "/"

    while let entry = enumerator.nextObject() as? URL {
      let std = entry.standardizedFileURL
      let name = std.lastPathComponent
      let values = try? std.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
      if values?.isDirectory == true {
        if excludeSet.contains(name) {
          enumerator.skipDescendants()
        }
        continue
      }
      guard values?.isRegularFile == true else { continue }
      if !options.includeGlobs.isEmpty,
        !options.includeGlobs.contains(where: { fnmatch($0, name, 0) == 0 })
      {
        continue
      }

      guard std.path.hasPrefix(srcPrefix) else { continue }
      let relPath = String(std.path.dropFirst(srcPrefix.count))
      let dstURL = dstRoot.appendingPathComponent(relPath, isDirectory: false)

      if try isDatalessOrEvicted(std) {
        try hydrate(std, timeoutSeconds: options.hydrateTimeoutSeconds)
        hydrated += 1
      }

      var srcStat = stat()
      guard stat(std.path, &srcStat) == 0 else {
        throw ArisooError.executionFailed("stat failed for \(relPath): errno=\(errno)")
      }
      var dstStat = stat()
      if stat(dstURL.path, &dstStat) == 0,
        dstStat.st_size == srcStat.st_size,
        dstStat.st_mtimespec.tv_sec == srcStat.st_mtimespec.tv_sec
      {
        skipped += 1
        continue
      }

      let dstDir = dstURL.deletingLastPathComponent()
      try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)

      seq += 1
      let tmpURL = dstDir.appendingPathComponent(".arisoo-tmp-\(getpid())-\(seq)")
      try copyFileStreamingNoMmap(from: std.path, to: tmpURL.path, mtime: srcStat.st_mtimespec)
      if rename(tmpURL.path, dstURL.path) != 0 {
        let code = errno
        unlink(tmpURL.path)
        throw ArisooError.executionFailed("rename failed for \(relPath): errno=\(code)")
      }
      copied += 1
      if copiedPaths.count < 50 {
        copiedPaths.append(relPath)
      }
    }

    return Report(
      copied: copied,
      hydrated: hydrated,
      skipped: skipped,
      copiedRelativePaths: copiedPaths
    )
  }

  private static func isDatalessOrEvicted(_ url: URL) throws -> Bool {
    var st = stat()
    if stat(url.path, &st) == 0 {
      #if os(macOS)
      if (st.st_flags & UInt32(SF_DATALESS)) != 0 {
        return true
      }
      #endif
    }
    if let status = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
      .ubiquitousItemDownloadingStatus
    {
      if status != .current {
        return true
      }
    }
    return false
  }

  private static func hydrate(_ url: URL, timeoutSeconds: Double) throws {
    let fm = FileManager.default
    try fm.startDownloadingUbiquitousItem(at: url)
    let deadline = Date().addingTimeInterval(max(1, timeoutSeconds))
    var sleepUs: useconds_t = 150_000
    while Date() < deadline {
      if try !isDatalessOrEvicted(url) {
        return
      }
      usleep(sleepUs)
      sleepUs = min(500_000, sleepUs + 50_000)
    }
    throw ArisooError.executionFailed(
      "Timed out waiting \(Int(timeoutSeconds))s for iCloud hydration of \(url.lastPathComponent)."
    )
  }

  /// POSIX streaming copy (64 KB buffer, zero `mmap`) with `fsync`, preserved mtime, and strict errors.
  private static func copyFileStreamingNoMmap(
    from srcPath: String,
    to tmpPath: String,
    mtime: timespec
  ) throws {
    let inFD = open(srcPath, O_RDONLY)
    guard inFD >= 0 else {
      throw ArisooError.executionFailed("open(read) failed for \(srcPath): errno=\(errno)")
    }
    defer { close(inFD) }

    let outFD = open(tmpPath, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
    guard outFD >= 0 else {
      throw ArisooError.executionFailed("open(write) failed for \(tmpPath): errno=\(errno)")
    }
    var keepOpen = true
    defer { if keepOpen { close(outFD) } }

    let bufSize = 65_536
    var buffer = [UInt8](repeating: 0, count: bufSize)
    while true {
      let bytesRead = buffer.withUnsafeMutableBytes { ptr in
        read(inFD, ptr.baseAddress, bufSize)
      }
      if bytesRead == 0 { break }
      if bytesRead < 0 {
        if errno == EINTR { continue }
        let code = errno
        unlink(tmpPath)
        throw ArisooError.executionFailed("read failed for \(srcPath): errno=\(code)")
      }
      var writtenTotal = 0
      while writtenTotal < bytesRead {
        let written = buffer.withUnsafeBytes { ptr in
          write(outFD, ptr.baseAddress!.advanced(by: writtenTotal), bytesRead - writtenTotal)
        }
        if written < 0 {
          if errno == EINTR { continue }
          let code = errno
          unlink(tmpPath)
          throw ArisooError.executionFailed("write failed for \(tmpPath): errno=\(code)")
        }
        writtenTotal += written
      }
    }

    if fsync(outFD) != 0 {
      let code = errno
      unlink(tmpPath)
      throw ArisooError.executionFailed("fsync failed for \(tmpPath): errno=\(code)")
    }
    keepOpen = false
    close(outFD)

    var times = [mtime, mtime]
    _ = times.withUnsafeMutableBufferPointer { ptr in
      utimensat(AT_FDCWD, tmpPath, ptr.baseAddress, 0)
    }
  }
}
