import ArgumentParser
import CryptoKit
import Foundation

struct Model: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Manage local whisper.cpp models.", subcommands: [Install.self, List.self, Use.self])

  struct Install: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Download and verify a model by name or choose one interactively.")
    @Argument(help: "Model name.") var name: WhisperModel?

    func run() async throws {
      let paths = Paths()
      let model: WhisperModel
      if let name {
        model = name
      } else {
        let available = WhisperModel.allCases.filter { !$0.installed(paths: paths) }
        guard !available.isEmpty else {
          print("All models are installed. Run 'reel model use' to choose the default.")
          return
        }
        var picker = ModelPicker(choices: available)
        guard let choice = try picker.choose(interactive: ModelPicker.interactive) else {
          print("Installation cancelled.")
          return
        }
        model = choice
      }
      let target = model.file(paths: paths)
      if FileManager.default.fileExists(atPath: target.path) {
        try model.verify(target)
      } else {
        writeError("Downloading \(model.rawValue) (\(model.size))...")
        let (download, response) = try await URLSession.shared.download(from: model.url)
        defer { try? FileManager.default.removeItem(at: download) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
          throw SpeechFailure("Could not download \(model.rawValue).")
        }
        try model.install(download, paths: paths)
        if try model.selectIfOnlyTranscriber(paths: paths) {
          writeError("Saved default: Whisper \(model.rawValue)")
        }
      }
      print(target.path)
    }
  }

  struct Use: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Set the default Whisper model or choose one interactively.")

    @Argument(help: "Installed transcription model (base or large-v3-turbo).")
    var name: String?

    func run() throws {
      let paths = Paths()
      let selected: WhisperModel
      if let name {
        guard let model = WhisperModel(rawValue: name), model != .silero else {
          throw ValidationError("Choose base or large-v3-turbo. Silero only detects speech.")
        }
        selected = model
      } else {
        guard let choice = try choose(paths: paths, interactive: ModelPicker.interactive) else {
          print("Default unchanged.")
          return
        }
        selected = choice
      }
      try selected.saveDefault(paths: paths)
      print("Saved default: Whisper \(selected.rawValue)")
      if ProcessInfo.processInfo.environment["REEL_WHISPER_MODEL"] != nil {
        writeError(
          "REEL_WHISPER_MODEL overrides the saved default. Run 'unset REEL_WHISPER_MODEL' to use it in this shell."
        )
      }
    }

    func choose(
      paths: Paths, interactive: Bool = false, input: () -> String? = { readLine() },
      output: (String) -> Void = writeError
    ) throws -> WhisperModel? {
      let choices = WhisperModel.allCases.filter { $0 != .silero && $0.installed(paths: paths) }
      guard !choices.isEmpty else {
        throw ValidationError("No transcription models installed. Run 'reel model install base'.")
      }
      let current = WhisperModel.savedDefault(paths: paths)
      var picker = ModelPicker(choices: choices, current: current)
      return try picker.choose(interactive: interactive, input: input, output: output)
    }
  }

  struct List: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Show the default model, installed models and active transcription.")

    func run() throws {
      print(WhisperSelection().listing(current: try TranscriptionProgress.current()))
    }
  }
}

// Resolve once so the CLI and the native engine always refer to the same file.
struct WhisperSelection {
  let path: String
  let model: WhisperModel?
  let paths: Paths
  let overridden: Bool

  init(
    requested: WhisperModel? = nil,
    override: String? = ProcessInfo.processInfo.environment["REEL_WHISPER_MODEL"],
    paths: Paths = Paths()
  ) {
    self.paths = paths
    overridden = requested == nil && override != nil
    let selected =
      requested?.file(paths: paths).path ?? override
      ?? WhisperModel.savedDefault(paths: paths).file(paths: paths).path
    path = selected
    model = WhisperModel.allCases.first { $0 != .silero && $0.file(paths: paths).path == selected }
  }

  var name: String { model?.rawValue ?? path }

  func listing(current: String? = nil) -> String {
    func row(_ name: String, _ size: String, _ status: String, _ role: String) -> String {
      [
        name.padding(toLength: 16, withPad: " ", startingAt: 0),
        size.padding(toLength: 10, withPad: " ", startingAt: 0),
        status.padding(toLength: 11, withPad: " ", startingAt: 0), role,
      ]
      .joined(separator: "  ").trimmingCharacters(in: .whitespaces)
    }
    let source = overridden ? " (REEL_WHISPER_MODEL)" : ""
    let missing = FileManager.default.isReadableFile(atPath: path) ? "" : " (unavailable)"
    var lines = [
      "Default model: Whisper \(name)\(source)\(missing)",
      "Running now:   \(current ?? "No transcription running")",
      "",
      "  " + row("MODEL", "SIZE", "STATUS", "ROLE"),
    ]
    for item in WhisperModel.allCases {
      let installed = item.installed(paths: paths)
      let role = item == .silero ? "voice detection" : (item == model ? "default" : "")
      let marker = item == model ? "* " : "  "
      lines.append(
        marker + row(item.rawValue, item.size, installed ? "installed" : "available", role))
    }
    return lines.joined(separator: "\n")
  }
}

enum WhisperModel: String, CaseIterable, ExpressibleByArgument {
  case base
  case turbo = "large-v3-turbo"
  case silero

  var size: String {
    switch self {
    case .base: return "141 MiB"
    case .turbo: return "1.51 GiB"
    case .silero: return "864 KiB"
    }
  }

  private var filename: String {
    self == .silero ? "ggml-silero-v6.2.0.bin" : "ggml-\(rawValue).bin"
  }

  var url: URL {
    let repo = self == .silero ? "ggml-org/whisper-vad" : "ggerganov/whisper.cpp"
    return URL(string: "https://huggingface.co/\(repo)/resolve/main/\(filename)")!
  }

  func file(paths: Paths = Paths()) -> URL {
    paths.state.appendingPathComponent("models").appendingPathComponent(filename)
  }

  func installed(paths: Paths) -> Bool {
    let url = file(paths: paths).resolvingSymlinksInPath()
    return FileManager.default.isReadableFile(atPath: url.path)
      && (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
  }

  static func savedDefault(paths: Paths) -> WhisperModel {
    let url = paths.state.appendingPathComponent("default-model")
    guard let text = try? String(contentsOf: url, encoding: .utf8),
      let model = WhisperModel(rawValue: text.trimmingCharacters(in: .whitespacesAndNewlines)),
      model != .silero
    else { return .base }
    return model
  }

  func selectIfOnlyTranscriber(paths: Paths) throws -> Bool {
    guard self != .silero,
      !Self.allCases.contains(where: { $0 != self && $0 != .silero && $0.installed(paths: paths) })
    else { return false }
    try saveDefault(paths: paths)
    return true
  }

  func saveDefault(paths: Paths) throws {
    guard self != .silero else { throw ValidationError("Silero only detects speech.") }
    guard installed(paths: paths) else {
      throw ValidationError("Run 'reel model install \(rawValue)' before selecting this model.")
    }
    try (rawValue + "\n").write(
      to: paths.state.appendingPathComponent("default-model"),
      atomically: true, encoding: .utf8)
  }

  func verify(_ file: URL) throws {
    let expected: String
    switch self {
    case .base: expected = "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe"
    case .turbo: expected = "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69"
    case .silero: expected = "2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987"
    }
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    var hash = SHA256()
    while let data = try handle.read(upToCount: 1024 * 1024), !data.isEmpty {
      hash.update(data: data)
    }
    guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == expected else {
      throw SpeechFailure("Checksum mismatch for \(rawValue). No model files were replaced.")
    }
  }

  func install(_ download: URL, paths: Paths = Paths()) throws {
    try verify(download)
    let target = file(paths: paths)
    let files = FileManager.default
    try files.createDirectory(
      at: target.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    try files.moveItem(at: download, to: target)
  }
}
