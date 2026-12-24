import Foundation
import Testing

@testable import Reel

struct WhisperTests {
  @Test func localRecognitionIsOptional() throws {
    let defaults = try Transcribe.parse([])
    #expect(!defaults.whisper)
    let command = try Transcribe.parse(["--whisper", "--language", "ru-RU", "--save", "test.m4a"])
    #expect(command.whisper && command.save)
    #expect(command.language == "ru-RU")
    #expect(command.file == "test.m4a")
  }

  @Test func selectsInstalledModels() throws {
    let command = try Transcribe.parse(["--model", "large-v3-turbo"])
    #expect(command.model == .turbo)
    #expect(throws: (any Error).self) { try Transcribe.parse(["--model", "silero"]) }
    #expect(throws: (any Error).self) { try Transcribe.parse(["--model", "unknown"]) }
    let install = try #require(Reel.parseAsRoot(["model", "install", "base"]) as? Model.Install)
    #expect(install.name == .base)
    #expect(try Reel.parseAsRoot(["model", "list"]) is Model.List)
  }

  @Test func nativeOffsetsAndMetadata() throws {
    let entry = try #require(
      Whisper.segment(text: " Привет! ", from: 120, to: 450, duration: 4, language: "ru"))
    #expect(entry.start == 1.2)
    #expect(entry.end == 4)
    #expect(entry.text == "Привет!")
    let result = Transcript(source: "talk.m4a", duration: 4, dialogue: [entry])
    #expect(try render(result, json: true).contains("\"confidence\" : null"))
    #expect(try render(result, json: false).contains("(ru): Привет!"))
    #expect(Whisper.segment(text: " ", from: 0, to: 50, duration: 4, language: "ru") == nil)
    #expect(Whisper.segment(text: "x", from: 400, to: 500, duration: 4, language: "ru") == nil)
  }

  @Test func rejectsCorruptModelWithoutReplacingExistingFile() throws {
    let paths = Paths(
      home: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    defer { try? FileManager.default.removeItem(at: paths.home) }
    let file = WhisperModel.base.file(paths: paths)
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("original".utf8).write(to: file)
    let partial = paths.home.appendingPathComponent("partial")
    try Data("truncated".utf8).write(to: partial)
    #expect(throws: SpeechFailure.self) { try WhisperModel.base.install(partial, paths: paths) }
    #expect(try Data(contentsOf: file) == Data("original".utf8))
  }
}
