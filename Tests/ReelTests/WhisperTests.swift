import Foundation
import Testing

@testable import Reel

struct WhisperTests {
  @Test func whisperIsTheDefault() throws {
    let defaults = try Transcribe.parse([])
    #expect(defaults.engine == .whisper)
    #expect(!defaults.noVAD)
    #expect(try Transcribe.parse(["--save"]).engine == .whisper)
    #expect(try Transcribe.parse(["--no-vad"]).noVAD)
    let command = try Transcribe.parse(["--whisper", "--language", "ru-RU", "--save", "test.m4a"])
    #expect(command.engine == .whisper && command.save)
    #expect(command.language == "ru-RU")
    #expect(command.file == "test.m4a")
  }

  @Test func appleSpeechRequiresExplicitSelection() throws {
    let apple = try Transcribe.parse(["--apple", "--language", "ru-RU"])
    #expect(apple.engine == .apple)
    #expect(apple.language == "ru-RU")
    for args in [
      ["--apple", "--whisper"], ["--whisper", "--apple"], ["--apple", "--model", "base"],
      ["--apple", "--no-vad"],
    ] {
      #expect(throws: (any Error).self) { try Transcribe.parse(args) }
    }
  }

  @Test func listsTheEffectiveModel() throws {
    let base = WhisperSelection(
      override: nil,
      paths: Paths(
        home: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)))
    #expect(base.model == .base)
    #expect(
      base.listing().split(separator: "\n").contains {
        $0.hasPrefix("* base ") && $0.hasSuffix("default")
      })
    #expect(base.listing().contains("voice detection"))
    let turbo = WhisperSelection(override: WhisperModel.turbo.file().path)
    #expect(turbo.model == .turbo)
    #expect(
      turbo.listing().split(separator: "\n").contains {
        $0.hasPrefix("* large-v3-turbo ") && $0.hasSuffix("default")
      })
    let custom = WhisperSelection(override: "/tmp/custom-model.bin")
    #expect(
      custom.listing().hasPrefix(
        "Default model: Whisper /tmp/custom-model.bin (REEL_WHISPER_MODEL)"))
    #expect(custom.model == nil)
    let explicit = WhisperSelection(requested: .base, override: custom.path)
    #expect(explicit.name == "base")
    #expect(explicit.path == WhisperModel.base.file().path)
  }

  @Test func distinguishesDefaultFromRunningModel() {
    let selection = WhisperSelection(
      override: nil,
      paths: Paths(
        home: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)))
    let idle = selection.listing()
    #expect(idle.hasPrefix("Default model: Whisper base"))
    #expect(idle.contains("Running now:   No transcription running"))
    let active = selection.listing(current: "Whisper large-v3-turbo | Progress: 35%")
    #expect(active.hasPrefix("Default model: Whisper base"))
    #expect(active.contains("Running now:   Whisper large-v3-turbo | Progress: 35%"))
    #expect(!active.contains("No transcription running"))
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

  @Test func raisesQuietAudioBeforeVoiceDetection() {
    var quiet: [Float] = [-0.02, 0.01, 0]
    #expect(Whisper.prepareForDetection(&quiet))
    #expect(quiet == [-0.5, 0.25, 0])
    var faint: [Float] = [0.002, -0.001]
    #expect(Whisper.prepareForDetection(&faint))
    #expect(faint == [0.064, -0.032])
  }

  @Test func leavesSilenceAndNormalAudioUnchanged() {
    let inputs: [[Float]] = [[], [0, 0], [0.0001, -0.0002], [-0.5, 0.02, 0.1]]
    for original in inputs {
      var samples = original
      #expect(!Whisper.prepareForDetection(&samples))
      #expect(samples == original)
    }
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
