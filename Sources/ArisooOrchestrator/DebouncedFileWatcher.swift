import CoreServices
import Dispatch
import Foundation

/// Watches a directory tree with FSEvents and coalesces bursts on a serial dispatch queue.
public final class DebouncedFileWatcher {
  private final class Debounce {
    let timer: any DispatchSourceTimer
    let delay: DispatchTimeInterval

    init(timer: any DispatchSourceTimer, delay: DispatchTimeInterval) {
      self.timer = timer
      self.delay = delay
    }
  }

  private let stream: FSEventStreamRef
  private let timer: any DispatchSourceTimer

  public init(
    url: URL, delay: DispatchTimeInterval = .milliseconds(300),
    onChange: @escaping @Sendable () -> Void
  ) throws {
    let queue = DispatchQueue(label: "arisoo.file-watcher")
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.setEventHandler(handler: onChange)
    let debounce = Debounce(timer: timer, delay: delay)
    var context = FSEventStreamContext(
      version: 0, info: Unmanaged.passUnretained(debounce).toOpaque(),
      retain: { info in
        guard let info else { return nil }
        return UnsafeRawPointer(Unmanaged<Debounce>.fromOpaque(info).retain().toOpaque())
      },
      release: { info in
        if let info { Unmanaged<Debounce>.fromOpaque(info).release() }
      },
      copyDescription: nil)
    let paths = [url.resolvingSymlinksInPath().path] as CFArray
    let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot
    guard let stream = FSEventStreamCreate(
      nil, { _, info, _, _, _, _ in
        guard let info else { return }
        let state = Unmanaged<Debounce>.fromOpaque(info).takeUnretainedValue()
        state.timer.schedule(
          deadline: .now() + state.delay, repeating: .never, leeway: .milliseconds(25))
      }, &context, paths, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.1,
      FSEventStreamCreateFlags(flags)
    ) else {
      timer.cancel()
      throw CocoaError(.fileReadUnknown)
    }
    FSEventStreamSetDispatchQueue(stream, queue)
    guard FSEventStreamStart(stream) else {
      FSEventStreamInvalidate(stream)
      FSEventStreamRelease(stream)
      timer.cancel()
      throw CocoaError(.fileReadUnknown)
    }
    self.stream = stream
    self.timer = timer
    timer.activate()
  }

  deinit {
    FSEventStreamStop(stream)
    FSEventStreamInvalidate(stream)
    FSEventStreamRelease(stream)
    timer.cancel()
  }
}
