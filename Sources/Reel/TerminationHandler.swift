import Darwin
import Foundation

// Convert terminal/process termination into the same graceful stop as the CLI.
final class TerminationHandler {
  private let sources: [DispatchSourceSignal]

  init(paths: Paths) {
    sources = [SIGTERM, SIGINT].map { number in
      signal(number, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler {
        do { _ = try Controller(paths: paths).stop() } catch {
          writeError("Cannot finalize recording: \(error.localizedDescription)")
          exit(1)
        }
      }
      source.resume()
      return source
    }
  }

  deinit {
    for source in sources { source.cancel() }
  }
}
