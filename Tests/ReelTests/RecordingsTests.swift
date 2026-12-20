import AppKit
import Foundation
import Testing

@testable import Reel

struct RecordingsTests {
  func directory() throws -> Paths {
    let paths = Paths(
      home: FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
        UUID().uuidString))
    try FileManager.default.createDirectory(at: paths.recordings, withIntermediateDirectories: true)
    return paths
  }

  func file(_ name: String, paths: Paths, date: TimeInterval, data: String = "audio") throws -> URL
  {
    let url = paths.recordings.appendingPathComponent(name)
    try Data(data.utf8).write(to: url)
    try FileManager.default.setAttributes(
      [.modificationDate: Date(timeIntervalSince1970: date)], ofItemAtPath: url.path)
    return url
  }

  @Test func selectsLatestCompletedRecording() throws {
    let paths = try directory()
    defer { try? FileManager.default.removeItem(at: paths.home) }
    _ = try file("old.m4a", paths: paths, date: 1)
    let expected = try file("latest recording.m4a", paths: paths, date: 2)
    _ = try file("recording.m4a", paths: paths, date: 3, data: "")
    let exporting = try file("exporting.m4a", paths: paths, date: 4)
    try Data("temporary".utf8).write(to: URL(fileURLWithPath: exporting.path + ".capture.mov"))
    _ = try file("other.txt", paths: paths, date: 5)
    _ = try file(".hidden.m4a", paths: paths, date: 6)
    try FileManager.default.createDirectory(
      at: paths.recordings.appendingPathComponent("directory.m4a"),
      withIntermediateDirectories: false)
    let symlink = paths.recordings.appendingPathComponent("symlink.m4a")
    try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: expected)
    #expect(
      try Recordings(paths: paths).latest().resolvingSymlinksInPath().path
        == expected.resolvingSymlinksInPath().path)
    #expect(
      try Transcribe.parse([]).input(recordings: Recordings(paths: paths)).resolvingSymlinksInPath()
        .path
        == expected.resolvingSymlinksInPath().path)
  }

  @Test(arguments: ["--text", "-t"])
  func lastTextPrintsSavedTranscriptPath(flag: String) throws {
    let paths = try directory()
    defer { try? FileManager.default.removeItem(at: paths.home) }
    _ = try file("old.m4a", paths: paths, date: 1)
    _ = try file("old.txt", paths: paths, date: 100, data: "Old transcript")
    _ = try file("latest recording.m4a", paths: paths, date: 2)
    let expected = try file("latest recording.txt", paths: paths, date: 3, data: "Привет мир")
    let command = try Last.parse([flag])
    #expect(try !Last.parse([]).text)
    #expect(command.text)
    let output = try command.output(recordings: Recordings(paths: paths))
    #expect(
      URL(fileURLWithPath: output).resolvingSymlinksInPath().path
        == expected.resolvingSymlinksInPath().path)
    #expect(!output.contains("Привет мир"))
  }

  @Test func lastTextDoesNotReturnAnOlderTranscript() throws {
    let paths = try directory()
    defer { try? FileManager.default.removeItem(at: paths.home) }
    _ = try file("old.m4a", paths: paths, date: 1)
    _ = try file("old.txt", paths: paths, date: 3)
    _ = try file("latest.m4a", paths: paths, date: 2)
    let command = try Last.parse(["--text"])
    do {
      _ = try command.output(recordings: Recordings(paths: paths))
      Issue.record("Expected a missing transcript error")
    } catch { #expect(error.localizedDescription.contains("reel text --save")) }
    try FileManager.default.createDirectory(
      at: paths.recordings.appendingPathComponent("latest.txt"), withIntermediateDirectories: false)
    #expect(throws: (any Error).self) { try command.output(recordings: Recordings(paths: paths)) }
  }

  @Test func copiesAFileURL() throws {
    let paths = try directory()
    defer { try? FileManager.default.removeItem(at: paths.home) }
    let expected = try file("a recording.m4a", paths: paths, date: 1)
    // A private pasteboard leaves the user's clipboard untouched.
    let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
    defer { pasteboard.releaseGlobally() }
    try Recordings(paths: paths).copy(pasteboard: pasteboard)
    let copied =
      pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
      as? [URL]
    #expect(
      copied?.map { $0.resolvingSymlinksInPath().path } == [expected.resolvingSymlinksInPath().path]
    )
  }

  @Test func opensLatestAndReportsLaunchFailure() throws {
    let paths = try directory()
    defer { try? FileManager.default.removeItem(at: paths.home) }
    let expected = try file("recording.m4a", paths: paths, date: 1)
    var opened: URL?
    try Recordings(paths: paths).open {
      opened = $0
      return true
    }
    #expect(opened?.resolvingSymlinksInPath().path == expected.resolvingSymlinksInPath().path)
    #expect(throws: (any Error).self) { try Recordings(paths: paths).open { _ in false } }
  }

  @Test(arguments: [false, true])
  func noRecordingsFailsWithoutOpeningOrClearingClipboard(missingDirectory: Bool) throws {
    let paths = try directory()
    defer { try? FileManager.default.removeItem(at: paths.home) }
    if missingDirectory { try FileManager.default.removeItem(at: paths.recordings) }
    let recordings = Recordings(paths: paths)
    #expect(throws: (any Error).self) { try Transcribe.parse([]).input(recordings: recordings) }
    let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
    defer { pasteboard.releaseGlobally() }
    pasteboard.setString("preserve this", forType: .string)
    #expect(throws: (any Error).self) { try recordings.copy(pasteboard: pasteboard) }
    #expect(pasteboard.string(forType: .string) == "preserve this")
    var launched = false
    #expect(throws: (any Error).self) {
      try recordings.open { _ in
        launched = true
        return true
      }
    }
    #expect(!launched)
  }
}
