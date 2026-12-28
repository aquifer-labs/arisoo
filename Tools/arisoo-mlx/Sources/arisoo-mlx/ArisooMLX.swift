import ArisooMLXCore
import Dispatch
import Foundation

@main
enum ArisooMLXMain {
  static func main() async {
    let options: CLIOptions
    do {
      options = try CLIOptions.parse(arguments: Array(CommandLine.arguments.dropFirst()))
    } catch CLIError.helpRequested {
      print(CLIOptions.usageText)
      return
    } catch {
      FileHandle.standardError.write(Data("\(error)\n".utf8))
      exit(2)
    }

    let hardwareGuard = HardwareGuard(minFreeRAMMB: options.minFreeRAMMB)
    let lifecycle = ModelLifecycleActor(options: options, hardwareGuard: hardwareGuard)
    await lifecycle.startMonitoring()

    let server = HTTPServer(
      host: options.host,
      port: options.port,
      modelID: options.model,
      lifecycle: lifecycle
    )

    do {
      try server.start()
    } catch {
      FileHandle.standardError.write(Data("[arisoo-mlx] failed to start: \(error)\n".utf8))
      exit(1)
    }

    await waitForTerminationSignal()
    server.stop()
    await lifecycle.shutdown()
  }

  private static func waitForTerminationSignal() async {
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      let signalQueue = DispatchQueue(label: "arisoo-mlx.signals")
      let holder = SignalHolder(continuation: continuation)
      signal(SIGINT, SIG_IGN)
      signal(SIGTERM, SIG_IGN)
      let intSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: signalQueue)
      let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: signalQueue)
      holder.sources = [intSource, termSource]
      intSource.setEventHandler { holder.fire() }
      termSource.setEventHandler { holder.fire() }
      intSource.resume()
      termSource.resume()
    }
  }
}

private final class SignalHolder: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<Void, Never>?
  var sources: [any DispatchSourceSignal] = []

  init(continuation: CheckedContinuation<Void, Never>) {
    self.continuation = continuation
  }

  func fire() {
    lock.lock()
    let pending = continuation
    continuation = nil
    let activeSources = sources
    sources.removeAll()
    lock.unlock()
    for source in activeSources {
      source.cancel()
    }
    pending?.resume()
  }
}
