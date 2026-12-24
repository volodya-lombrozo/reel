import ArgumentParser
import CryptoKit
import Foundation

struct Model: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Manage local whisper.cpp models.", subcommands: [Install.self, List.self])

  struct Install: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Download and verify a model.")
    @Argument(help: "Model name.") var name: WhisperModel

    func run() async throws {
      let target = name.file()
      if FileManager.default.fileExists(atPath: target.path) {
        try name.verify(target)
      } else {
        writeError("Downloading \(name.rawValue) (\(name.size))...")
        let (download, response) = try await URLSession.shared.download(from: name.url)
        defer { try? FileManager.default.removeItem(at: download) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
          throw SpeechFailure("Could not download \(name.rawValue).")
        }
        try name.install(download)
      }
      print(target.path)
    }
  }

  struct List: ParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Show available and installed models.")
    func run() {
      for model in WhisperModel.allCases {
        let installed = FileManager.default.isReadableFile(atPath: model.file().path)
        print("\(model.rawValue)\t\(model.size)\t\(installed ? "installed" : "available")")
      }
    }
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
