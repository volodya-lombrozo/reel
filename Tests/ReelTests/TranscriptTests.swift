import AppKit
import ArgumentParser
import XCTest

@testable import Reel

final class TranscriptTests: XCTestCase {
  func testExistingTranscriptSkipsRecognitionAndPreservesFile() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let audio = directory.appendingPathComponent("discussion.m4a")
    let saved = directory.appendingPathComponent("discussion.txt")
    // Invalid audio makes this fail if the command reaches AVFoundation or Speech.
    try Data("not audio".utf8).write(to: audio)
    let text = "Existing transcript test fixture"
    try text.write(to: saved, atomically: true, encoding: .utf8)
    let before = try saved.resourceValues(forKeys: [.contentModificationDateKey])
    let command = try Transcribe.parse([audio.path])
    try await command.run()
    let after = try saved.resourceValues(forKeys: [.contentModificationDateKey])
    XCTAssertEqual(before.contentModificationDate, after.contentModificationDate)
    XCTAssertEqual(try command.existingOutput(from: audio), text)

    let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
    defer { pasteboard.releaseGlobally() }
    let saving = try Transcribe.parse(["--save", audio.path])
    XCTAssertEqual(try saving.existingOutput(from: audio, pasteboard: pasteboard), saved.path)
    XCTAssertEqual(pasteboard.string(forType: .string), saved.path)
    XCTAssertNil(try Transcribe.parse(["--force", audio.path]).existingOutput(from: audio))
    XCTAssertNil(try Transcribe.parse(["--json", audio.path]).existingOutput(from: audio))

    try Data().write(to: saved)
    XCTAssertNil(try command.existingOutput(from: audio))
  }

  func testPauseGroupingAndOffsets() throws {
    let candidate = Candidate(
      language: "ru-RU",
      words: [
        Word(text: "Привет", start: 1, duration: 0.5, confidence: 0.9),
        Word(text: "мир", start: 1.6, duration: 0.4, confidence: 0.8),
        Word(text: "Да", start: 3.5, duration: 0.5, confidence: 0.7),
      ])
    let entries = dialogue(from: candidate, offset: 50)
    XCTAssertEqual(entries.count, 2)
    XCTAssertEqual(entries[0].text, "Привет мир")
    XCTAssertEqual(entries[0].start, 51)
    XCTAssertEqual(entries[1].end, 54)
    let transcript = Transcript(source: "/audio.m4a", duration: 60, dialogue: entries)
    let data = Data(try render(transcript, json: true).utf8)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let rows = try XCTUnwrap(json["dialogue"] as? [[String: Any]])
    XCTAssertTrue(rows[0]["speaker"] is NSNull)
    XCTAssertEqual(rows[0]["language"] as? String, "ru-RU")
    XCTAssertTrue(try render(transcript, json: false).contains("Привет мир"))
  }

  func testCLIValidation() throws {
    let defaults = try XCTUnwrap(Reel.parseAsRoot(["text"]) as? Transcribe)
    XCTAssertNil(defaults.file)
    XCTAssertFalse(defaults.json)
    XCTAssertFalse(defaults.save)
    let saving = try XCTUnwrap(Reel.parseAsRoot(["text", "--save", "--json"]) as? Transcribe)
    XCTAssertTrue(saving.save)
    XCTAssertTrue(saving.json)
    let latestJSON = try XCTUnwrap(Reel.parseAsRoot(["text", "--json"]) as? Transcribe)
    XCTAssertNil(latestJSON.file)
    XCTAssertTrue(latestJSON.json)
    XCTAssertThrowsError(try Reel.parseAsRoot(["text", "--language"]))
    XCTAssertThrowsError(try Reel.parseAsRoot(["text", "--bad", "file.m4a"]))
    XCTAssertThrowsError(try Reel.parseAsRoot(["text", "one", "two"]))
    let options = try XCTUnwrap(
      Reel.parseAsRoot(["text", "--json", "--language", "en-US", "--", "-audio.m4a"])
        as? Transcribe)
    XCTAssertTrue(options.json)
    XCTAssertEqual(options.language, "en-US")
    XCTAssertEqual(options.file, "-audio.m4a")
  }

  func testExplicitFileOverridesLatest() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try Data("audio".utf8).write(to: file)
    defer { try? FileManager.default.removeItem(at: file) }
    let command = try XCTUnwrap(Reel.parseAsRoot(["text", file.path]) as? Transcribe)
    let missingRecordings = Recordings(paths: Paths(home: file.appendingPathComponent("missing")))
    XCTAssertEqual(try command.input(recordings: missingRecordings), file)
  }

  func testSaveBesideAudioAndCopyPath() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let audio = directory.appendingPathComponent("a conversation.m4a")
    try Data("audio".utf8).write(to: audio)
    let transcript = Transcript(
      source: audio.path, duration: 1,
      dialogue: [Dialogue(start: 0, end: 1, language: "ru-RU", text: "Привет", confidence: 1)])
    let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
    defer { pasteboard.releaseGlobally() }

    for json in [false, true] {
      let arguments = ["text", "--save"] + (json ? ["--json"] : [])
      let command = try XCTUnwrap(Reel.parseAsRoot(arguments) as? Transcribe)
      let destination = directory.appendingPathComponent(
        json ? "a conversation.json" : "a conversation.txt")
      try "old transcript".write(to: destination, atomically: true, encoding: .utf8)
      XCTAssertEqual(
        try command.output(transcript, from: audio, pasteboard: pasteboard), destination.path)
      XCTAssertEqual(
        try String(contentsOf: destination, encoding: .utf8),
        try render(transcript, json: json) + "\n")
      XCTAssertEqual(pasteboard.string(forType: .string), destination.path)
    }
    XCTAssertEqual(try String(contentsOf: audio, encoding: .utf8), "audio")
  }

  func testSaveFailurePreservesClipboard() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let audio = directory.appendingPathComponent("conversation.m4a")
    let destination = directory.appendingPathComponent("conversation.txt")
    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
    let transcript = Transcript(source: audio.path, duration: 0, dialogue: [])
    let pasteboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
    defer { pasteboard.releaseGlobally() }
    pasteboard.setString("preserve this", forType: .string)

    let stdout = try XCTUnwrap(Reel.parseAsRoot(["text"]) as? Transcribe)
    XCTAssertEqual(try stdout.output(transcript, from: audio, pasteboard: pasteboard), "")
    XCTAssertEqual(pasteboard.string(forType: .string), "preserve this")
    let saving = try XCTUnwrap(Reel.parseAsRoot(["text", "--save"]) as? Transcribe)
    XCTAssertThrowsError(try saving.output(transcript, from: audio, pasteboard: pasteboard))
    XCTAssertEqual(pasteboard.string(forType: .string), "preserve this")
  }
}
