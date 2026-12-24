import ArgumentParser
import Darwin
import Foundation

extension Paths {
  var transcriptionLock: URL { state.appendingPathComponent("transcription.lock") }
  var transcriptionProgress: URL { state.appendingPathComponent("transcription.progress") }
}

struct TranscriptionProgress: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "progress", abstract: "Show the current transcription progress.")

  @Flag(name: .shortAndLong, help: "Print changes until transcription stops.")
  var follow = false

  func run() throws {
    var previous: String?
    while let message = try Self.current() {
      if message != previous {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
        previous = message
      }
      guard follow else { return }
      Thread.sleep(forTimeInterval: 1)
    }
    print("No transcription is running.")
  }

  static func current(paths: Paths = Paths()) throws -> String? {
    // A lock file survives normal exits and crashes. Only a held lock indicates activity.
    let fd = open(paths.transcriptionLock.path, O_RDONLY | O_CLOEXEC)
    guard fd >= 0 else {
      if errno == ENOENT { return nil }
      throw posixError("open transcription lock")
    }
    defer { Darwin.close(fd) }
    if flock(fd, LOCK_SH | LOCK_NB) == 0 { return nil }
    guard errno == EWOULDBLOCK else { throw posixError("check transcription lock") }
    return (try? String(contentsOf: paths.transcriptionProgress, encoding: .utf8))
      ?? "Transcription in progress."
  }
}
