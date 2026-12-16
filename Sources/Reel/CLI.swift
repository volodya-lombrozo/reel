import ArgumentParser
import Foundation

func writeError(_ message: String) {
  FileHandle.standardError.write(Data((message + "\n").utf8))
}

@main
struct Reel: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "reel",
    abstract: "Record system audio and microphone input on macOS.",
    version: ReelVersion.current,
    subcommands: [
      Start.self, Stop.self, Status.self, Last.self, Open.self, Version.self, Record.self,
    ]
  )
}

struct Start: ParsableCommand {
  static let configuration = CommandConfiguration(abstract: "Start recording in the background.")
  func run() throws { try Controller().start() }
}

struct Stop: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Stop recording and print the saved file path.")
  func run() throws { print(try Controller().stop()) }
}

struct Status: ParsableCommand {
  static let configuration = CommandConfiguration(abstract: "Show whether a recording is active.")
  func run() throws { print(try Controller().status() ? "recording" : "idle") }
}

struct Last: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Copy the latest recording file to the clipboard.")
  func run() throws { print(try Recordings().copy().path) }
}

struct Open: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Open the latest recording in the default app.")
  func run() throws { try Recordings().open() }
}

struct Version: ParsableCommand {
  static let configuration = CommandConfiguration(abstract: "Print the current Reel version.")
  func run() { print(ReelVersion.current) }
}

struct Record: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "_record", shouldDisplay: false)
  func run() async throws {
    // Detach from the invoking terminal. All standard handles are redirected by start.
    _ = setsid()
    let paths = Paths()
    var started = false
    var termination: TerminationHandler?
    defer { withExtendedLifetime(termination) {} }
    do {
      try await Daemon(paths: paths) { try NativeSession(destination: $0) }.run {
        try ProtocolMessage(ready: true).write(to: FileHandle.standardOutput)
        started = true
        try FileHandle.standardOutput.close()
        termination = TerminationHandler(paths: paths)
      }
    } catch {
      // Startup failures still have stdout connected to the parent.
      if !started {
        try? ProtocolMessage(error: error.localizedDescription).write(to: FileHandle.standardOutput)
      }
      throw error
    }
  }
}
