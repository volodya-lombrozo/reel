import Foundation
import Testing

@testable import Reel

struct TranscriptionLockTests {
  @Test func rejectsOverlapAndReleasesAfterFailure() throws {
    let paths = Paths(
      home: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    defer { try? FileManager.default.removeItem(at: paths.home) }
    do {
      let lock = try TranscriptionLock(paths: paths)
      defer { withExtendedLifetime(lock) {} }
      do {
        _ = try TranscriptionLock(paths: paths)
        Issue.record("Overlapping transcription must be rejected")
      } catch {
        #expect(error.localizedDescription.contains("A transcription is already running"))
      }
      throw SpeechFailure("Simulated recognition failure")
    } catch {
      #expect(error.localizedDescription == "Simulated recognition failure")
    }
    let next = try TranscriptionLock(paths: paths)
    withExtendedLifetime(next) {}
  }

  @Test func reportsUnwritableState() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    try Data().write(to: home.appendingPathComponent(".reel"))
    #expect(throws: (any Error).self) { try TranscriptionLock(paths: Paths(home: home)) }
  }
}
