import ArgumentParser
import XCTest

@testable import Reel

final class TranscriptTests: XCTestCase {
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
}
