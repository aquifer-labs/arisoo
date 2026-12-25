import ArisooCore
import Darwin
import Foundation

/// Owns the group's leader and output descriptors on one Dispatch worker.
struct ChildProcess {
  private let pid: pid_t
  private let stdout: OutputPipe
  private let stderr: OutputPipe

  init(arguments: [String], environment: [String: String], workingDirectory: String?) throws {
    let stdout = try OutputPipe()
    let stderr: OutputPipe
    do {
      stderr = try OutputPipe()
    } catch {
      stdout.closeBoth()
      throw error
    }
    do {
      pid = try Self.spawn(
        arguments: arguments,
        environment: environment,
        workingDirectory: workingDirectory,
        stdout: stdout.writer,
        stderr: stderr.writer
      )
    } catch {
      stdout.closeBoth()
      stderr.closeBoth()
      throw error
    }
    close(stdout.writer)
    close(stderr.writer)
    self.stdout = stdout
    self.stderr = stderr
  }

  struct Capture {
    let exitCode: Int32
    let stdout: Data
    let stderr: Data
    let resultLine: Data?
  }

  func collect(
    started: ContinuousClock.Instant,
    timeout: Double,
    tailCapacity: Int,
    onStdout: ((ArraySlice<UInt8>) -> Void)? = nil,
    onStderr: ((ArraySlice<UInt8>) -> Void)? = nil,
    isCancelled: () -> Bool
  ) throws -> Capture {
    var reaped = false
    defer {
      close(stdout.reader)
      close(stderr.reader)
      if !reaped {
        kill(-pid, SIGKILL)
        while waitpid(pid, nil, 0) == -1 && errno == EINTR {}
      }
    }

    let clock = ContinuousClock()
    let deadline = started.advanced(by: .seconds(min(timeout, Double(Int32.max))))
    var termination: ContinuousClock.Instant?
    var wasCancelled = false
    var descriptors = [
      pollfd(fd: stdout.reader, events: Int16(POLLIN), revents: 0),
      pollfd(fd: stderr.reader, events: Int16(POLLIN), revents: 0),
    ]
    var stdoutTail = Data()
    var stderrTail = Data()
    var lastLine = LastLine()
    var buffer = [UInt8](repeating: 0, count: 8 * 1024)

    while true {
      let now = clock.now
      if let termination {
        if now >= termination {
          if wasCancelled { throw CancellationError() }
          throw ArisooError.timeout("External job exceeded its time limit")
        }
      } else if now >= deadline || isCancelled() {
        // Keep the leader waitable until the last signal so the PGID cannot be recycled.
        wasCancelled = isCancelled()
        kill(-pid, SIGTERM)
        termination = now.advanced(by: .seconds(2))
      } else if descriptors.allSatisfy({ $0.fd < 0 }) {
        var status: Int32 = 0
        let child = waitpid(pid, &status, WNOHANG)
        if child == pid {
          reaped = true
          let signal = status & 0x7f
          let exitCode = signal == 0 ? (status >> 8) & 0xff : 128 + signal
          lastLine.finish()
          return Capture(
            exitCode: exitCode,
            stdout: stdoutTail,
            stderr: stderrTail,
            resultLine: lastLine.value
          )
        }
        if child == -1 && errno != EINTR {
          if errno == ECHILD { reaped = true }
          throw ArisooError.executionFailed("Could not wait for external job")
        }
      }

      let ready = poll(&descriptors, nfds_t(descriptors.count), 50)
      if ready < 0 {
        if errno == EINTR { continue }
        throw ArisooError.executionFailed("Could not poll external job output")
      }
      for index in descriptors.indices where descriptors[index].revents != 0 {
        let count = read(descriptors[index].fd, &buffer, buffer.count)
        if count > 0 {
          let bytes = buffer.prefix(count)
          if index == 0 {
            Self.append(bytes, to: &stdoutTail, capacity: tailCapacity)
            onStdout?(bytes)
            lastLine.append(bytes)
          } else {
            Self.append(bytes, to: &stderrTail, capacity: tailCapacity)
            onStderr?(bytes)
          }
        } else if count == 0 {
          descriptors[index].fd = -1
        } else if errno != EAGAIN && errno != EINTR {
          throw ArisooError.executionFailed("Could not read external job output")
        }
      }
    }
  }

  private static func append(_ bytes: ArraySlice<UInt8>, to tail: inout Data, capacity: Int) {
    tail.append(contentsOf: bytes)
    if tail.count > capacity { tail.removeFirst(tail.count - capacity) }
  }

  private static func spawn(
    arguments: [String],
    environment: [String: String],
    workingDirectory: String?,
    stdout: Int32,
    stderr: Int32
  ) throws -> pid_t {
    var actions: posix_spawn_file_actions_t?
    try check(posix_spawn_file_actions_init(&actions))
    defer { posix_spawn_file_actions_destroy(&actions) }
    try check(posix_spawn_file_actions_adddup2(&actions, stdout, STDOUT_FILENO))
    try check(posix_spawn_file_actions_adddup2(&actions, stderr, STDERR_FILENO))
    try check(posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0))

    var attributes: posix_spawnattr_t?
    try check(posix_spawnattr_init(&attributes))
    defer { posix_spawnattr_destroy(&attributes) }
    let flags = POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT
      | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK
    try check(posix_spawnattr_setflags(&attributes, Int16(flags)))
    try check(posix_spawnattr_setpgroup(&attributes, 0))
    var signals = sigset_t()
    sigemptyset(&signals)
    try check(posix_spawnattr_setsigmask(&attributes, &signals))
    for signal in [SIGTERM, SIGINT, SIGPIPE, SIGHUP, SIGQUIT] { sigaddset(&signals, signal) }
    try check(posix_spawnattr_setsigdefault(&attributes, &signals))

    // env treats NAME=VALUE as an assignment, even after its option terminator.
    guard let executable = arguments.first,
      !executable.contains("=") || executable.contains("/")
    else { throw ArisooError.invalidConfig("Invalid external executable name") }
    var command = arguments
    if executable.contains("/") {
      if let workingDirectory, !executable.hasPrefix("/") {
        command[0] = URL(filePath: workingDirectory, directoryHint: .isDirectory)
          .appending(path: executable).standardizedFileURL.path
      }
    } else {
      command = ["/usr/bin/env", "--"] + arguments
    }
    if let workingDirectory {
      if #available(macOS 26, *) {
        try check(posix_spawn_file_actions_addchdir(&actions, workingDirectory))
      } else {
        command = [
          "/bin/sh", "-c", "cd -- \"$1\" || exit 126; shift; exec \"$@\"", "arisoo",
          workingDirectory,
        ] + command
      }
    }
    var pid: pid_t = 0
    try withCStrings(command) { argv in
      try withCStrings(environment.map { "\($0.key)=\($0.value)" }) { envp in
        try check(posix_spawn(&pid, command[0], &actions, &attributes, argv, envp))
      }
    }
    return pid
  }

  private static func withCStrings<T>(
    _ strings: [String],
    _ body: (UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) throws -> T
  ) throws -> T {
    var pointers: [UnsafeMutablePointer<CChar>?] = []
    pointers.reserveCapacity(strings.count + 1)
    defer { for pointer in pointers { free(pointer) } }
    for string in strings {
      guard let copy = strdup(string) else {
        throw ArisooError.executionFailed("Could not allocate external job arguments")
      }
      pointers.append(copy)
    }
    pointers.append(nil)
    return try pointers.withUnsafeMutableBufferPointer { try body($0.baseAddress!) }
  }

  private static func check(_ code: Int32) throws {
    guard code == 0 else {
      throw ArisooError.executionFailed("Could not start external job (errno \(code))")
    }
  }

  private struct OutputPipe {
    let reader: Int32
    let writer: Int32

    init() throws {
      var descriptors: [Int32] = [-1, -1]
      guard pipe(&descriptors) == 0 else {
        throw ArisooError.executionFailed("Could not create external job pipe")
      }
      do {
        for index in descriptors.indices {
          let descriptor = descriptors[index]
          if descriptor <= STDERR_FILENO {
            let duplicate = fcntl(descriptor, F_DUPFD_CLOEXEC, STDERR_FILENO + 1)
            guard duplicate >= 0 else {
              throw ArisooError.executionFailed("Could not duplicate external job pipe")
            }
            close(descriptor)
            descriptors[index] = duplicate
          } else if fcntl(descriptor, F_SETFD, FD_CLOEXEC) < 0 {
            try ChildProcess.check(errno)
          }
        }
        if fcntl(descriptors[0], F_SETFL, O_NONBLOCK) < 0 {
          try ChildProcess.check(errno)
        }
      } catch {
        for descriptor in descriptors { close(descriptor) }
        throw error
      }
      reader = descriptors[0]
      writer = descriptors[1]
    }

    func closeBoth() {
      close(reader)
      close(writer)
    }
  }

  private struct LastLine {
    private static let capacity = 16 * 1024
    private var line = Data()
    private var isBlank = true
    private var overflow = false
    private(set) var value: Data?

    mutating func append(_ bytes: ArraySlice<UInt8>) {
      var start = bytes.startIndex
      for end in bytes.indices where bytes[end] == 10 {
        appendFragment(bytes[start..<end])
        finish()
        start = end + 1
      }
      appendFragment(bytes[start...])
    }

    mutating func finish() {
      if !isBlank { value = overflow ? nil : line }
      line.removeAll(keepingCapacity: true)
      isBlank = true
      overflow = false
    }

    private mutating func appendFragment(_ bytes: ArraySlice<UInt8>) {
      if isBlank {
        isBlank = bytes.allSatisfy { (9...13).contains($0) || $0 == 32 }
      }
      if !overflow && line.count + bytes.count <= Self.capacity {
        line.append(contentsOf: bytes)
      } else {
        overflow = true
      }
    }
  }
}
