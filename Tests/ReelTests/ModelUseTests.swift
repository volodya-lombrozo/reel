import Foundation
import Testing

@testable import Reel

struct ModelUseTests {
  private func fixture(_ models: [WhisperModel]) throws -> Paths {
    let paths = Paths(
      home: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    try FileManager.default.createDirectory(
      at: paths.state.appendingPathComponent("models"), withIntermediateDirectories: true)
    for model in models {
      try Data("fixture".utf8).write(to: model.file(paths: paths))
    }
    return paths
  }

  @Test func selectsInstalledModelsAndRetriesInvalidInput() throws {
    let paths = try fixture([.base, .turbo, .silero])
    defer { try? FileManager.default.removeItem(at: paths.home) }
    let picker = try #require(Reel.parseAsRoot(["model", "use"]) as? Model.Use)
    #expect(picker.name == nil)
    var input = ["silero", "9", "2"].makeIterator()
    var lines: [String] = []
    let selected = try picker.choose(
      paths: paths, input: { input.next() }, output: { lines.append($0) })
    #expect(selected == .turbo)
    #expect(lines.contains { $0.contains("base") && $0.contains("current default") })
    #expect(!lines.contains { $0.contains("silero") })
    var byName = ["base"].makeIterator()
    #expect(try picker.choose(paths: paths, input: { byName.next() }, output: { _ in }) == .base)
  }

  @Test func acceptsLinkedModelsButNotBrokenLinks() throws {
    let paths = try fixture([])
    defer { try? FileManager.default.removeItem(at: paths.home) }
    let target = paths.home.appendingPathComponent("model.bin")
    try FileManager.default.createSymbolicLink(
      at: WhisperModel.base.file(paths: paths), withDestinationURL: target)
    #expect(!WhisperModel.base.installed(paths: paths))
    try Data("model".utf8).write(to: target)
    #expect(WhisperModel.base.installed(paths: paths))
  }

  @Test func persistsChoiceAndRespectsOverrides() throws {
    let paths = try fixture([.base, .turbo])
    defer { try? FileManager.default.removeItem(at: paths.home) }
    let direct = try #require(Reel.parseAsRoot(["model", "use", "large-v3-turbo"]) as? Model.Use)
    #expect(direct.name == "large-v3-turbo")
    try WhisperModel.turbo.saveDefault(paths: paths)
    #expect(WhisperSelection(override: nil, paths: paths).model == .turbo)
    #expect(WhisperSelection(override: "/custom.bin", paths: paths).path == "/custom.bin")
    #expect(
      WhisperSelection(requested: .base, override: "/custom.bin", paths: paths).model == .base)
    #expect(WhisperModel.savedDefault(paths: paths) == .turbo)
  }

  @Test func cancellationAndMissingModelsPreserveChoice() throws {
    let paths = try fixture([.turbo, .silero])
    defer { try? FileManager.default.removeItem(at: paths.home) }
    try WhisperModel.turbo.saveDefault(paths: paths)
    let picker = try Model.Use.parse([])
    for answer: String? in ["", "q", nil] {
      #expect(try picker.choose(paths: paths, input: { answer }, output: { _ in }) == nil)
    }
    #expect(throws: (any Error).self) { try WhisperModel.base.saveDefault(paths: paths) }
    #expect(throws: (any Error).self) { try WhisperModel.silero.saveDefault(paths: paths) }
    #expect(WhisperModel.savedDefault(paths: paths) == .turbo)
    try FileManager.default.removeItem(at: WhisperModel.turbo.file(paths: paths))
    #expect(throws: (any Error).self) {
      try picker.choose(paths: paths, input: { nil }, output: { _ in })
    }
  }

  @Test func firstTranscriptionModelBecomesDefaultEvenWithSilero() throws {
    let paths = try fixture([.silero, .turbo])
    defer { try? FileManager.default.removeItem(at: paths.home) }
    #expect(try !WhisperModel.silero.selectIfOnlyTranscriber(paths: paths))
    #expect(try WhisperModel.turbo.selectIfOnlyTranscriber(paths: paths))
    try Data("base".utf8).write(to: WhisperModel.base.file(paths: paths))
    #expect(try !WhisperModel.base.selectIfOnlyTranscriber(paths: paths))
    #expect(WhisperSelection(override: nil, paths: paths).model == .turbo)
  }

  @Test func installWithoutNameOffersPickerIncludingSilero() throws {
    let command = try #require(Reel.parseAsRoot(["model", "install"]) as? Model.Install)
    #expect(command.name == nil)
    var picker = ModelPicker(choices: [.base, .silero])
    var lines: [String] = []
    let result = try picker.choose(
      interactive: false, input: { "silero" }, output: { lines.append($0) })
    #expect(result == .silero)
    #expect(lines.contains { $0.contains("voice detection only") })
    #expect(!lines.contains { $0.contains("current default") })
  }
}
