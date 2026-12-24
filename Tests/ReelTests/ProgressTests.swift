import Foundation
import Testing

@testable import Reel

struct ProgressTests {
  @Test func parsesFollow() throws {
    for flag in ["--follow", "-f"] {
      let command = try #require(Reel.parseAsRoot(["progress", flag]) as? TranscriptionProgress)
      #expect(command.follow)
    }
  }

  @Test func tracksOnlyTheActiveWorker() throws {
    let paths = Paths(
      home: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    defer { try? FileManager.default.removeItem(at: paths.home) }
    #expect(try TranscriptionProgress.current(paths: paths) == nil)
    do {
      let worker = try TranscriptionLock(paths: paths)
      defer { withExtendedLifetime(worker) {} }
      worker.begin(paths.home.appendingPathComponent("sample.m4a"), using: "Whisper large-v3-turbo")
      #expect(
        try TranscriptionProgress.current(paths: paths)
          == "Transcribing sample.m4a with Whisper large-v3-turbo.")
      worker.update("Progress: 45%")
      #expect(
        try TranscriptionProgress.current(paths: paths) == "Whisper large-v3-turbo | Progress: 45%")
      #expect(throws: (any Error).self) { try TranscriptionLock(paths: paths) }
    }
    #expect(!FileManager.default.fileExists(atPath: paths.transcriptionProgress.path))
    try Data("stale".utf8).write(to: paths.transcriptionProgress)
    #expect(try TranscriptionProgress.current(paths: paths) == nil)
  }

  @Test func ignoresUnrelatedRaycastLogsBeforeFirstUpdate() throws {
    let paths = Paths(
      home: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    defer { try? FileManager.default.removeItem(at: paths.home) }
    let worker = try TranscriptionLock(paths: paths)
    defer { withExtendedLifetime(worker) {} }
    let log = paths.state.appendingPathComponent("transcription.aB1234")
    try Data("Transcribing old.m4a\nProgress: 5%\n".utf8).write(to: log)
    #expect(try TranscriptionProgress.current(paths: paths) == "Transcription in progress.")
  }
}
