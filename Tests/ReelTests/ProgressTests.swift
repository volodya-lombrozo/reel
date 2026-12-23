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
      worker.update("Transcribing sample.m4a.")
      #expect(try TranscriptionProgress.current(paths: paths) == "Transcribing sample.m4a.")
      worker.update("Progress: 45%")
      #expect(try TranscriptionProgress.current(paths: paths) == "Progress: 45%")
      #expect(throws: (any Error).self) { try TranscriptionLock(paths: paths) }
    }
    #expect(!FileManager.default.fileExists(atPath: paths.transcriptionProgress.path))
    try Data("stale".utf8).write(to: paths.transcriptionProgress)
    #expect(try TranscriptionProgress.current(paths: paths) == nil)
  }

  @Test func readsActiveRaycastLogFromBeforeUpgrade() throws {
    let paths = Paths(
      home: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    defer { try? FileManager.default.removeItem(at: paths.home) }
    let worker = try TranscriptionLock(paths: paths)
    defer { withExtendedLifetime(worker) {} }
    let log = paths.state.appendingPathComponent("transcription.aB1234")
    let contents = "Transcribing test.m4a\nProgress: 1%\nProgress: 5%\nWarning: low confidence\n"
    try Data(contents.utf8).write(to: log)
    #expect(try TranscriptionProgress.current(paths: paths) == "Progress: 5%")
    try Data((contents + "Transcription complete (100%).\n").utf8).write(to: log)
    #expect(try TranscriptionProgress.current(paths: paths) == "Transcription in progress.")
  }
}
