import Darwin
import Foundation

/// Replaces a file with data staged and synchronized in the destination directory.
public enum AtomicFile {
  public static func write(_ data: Data, to destination: URL, permissions: mode_t = 0o600) throws {
    let temporary = destination.deletingLastPathComponent().appending(path: ".arisoo-\(UUID())")
    let fd = open(
      temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, permissions)
    guard fd >= 0 else { throw error(errno, path: destination.path) }
    defer { _ = unlink(temporary.path) }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    try handle.write(contentsOf: data)
    try handle.synchronize()
    try handle.close()
    guard rename(temporary.path, destination.path) == 0 else {
      throw error(errno, path: destination.path)
    }
  }

  private static func error(_ code: Int32, path: String) -> NSError {
    NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: path])
  }
}
