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
    if let message = try? String(contentsOf: paths.transcriptionProgress, encoding: .utf8) {
      return message
    }
    return legacyProgress(paths: paths) ?? "Transcription in progress."
  }

  // A Raycast worker started before the upgrade only reports progress in its log.
  private static func legacyProgress(paths: Paths) -> String? {
    guard
      let files = try? FileManager.default.contentsOfDirectory(
        at: paths.state,
        includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])
    else { return nil }
    let logs = files.compactMap { url -> (URL, Date)? in
      guard url.lastPathComponent.hasPrefix("transcription."), url.pathExtension.count == 6,
        let values = try? url.resourceValues(forKeys: [
          .contentModificationDateKey, .isRegularFileKey,
        ]),
        values.isRegularFile == true, let date = values.contentModificationDate
      else { return nil }
      return (url, date)
    }
    for (url, _) in logs.sorted(by: { $0.1 > $1.1 }) {
      guard let log = try? String(contentsOf: url, encoding: .utf8),
        log.hasPrefix("Transcribing ")
      else { continue }
      let lines = log.split(separator: "\n")
      if lines.contains(where: {
        $0.hasPrefix("Transcription complete") || $0.hasPrefix("Reel exited")
      }) {
        return nil
      }
      return lines.last(where: { $0.hasPrefix("Progress:") }).map(String.init)
    }
    return nil
  }
}
