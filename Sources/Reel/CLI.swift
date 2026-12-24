import AppKit
import ArgumentParser
import Foundation

func writeError(_ message: String) {
  FileHandle.standardError.write(Data((message + "\n").utf8))
}

@main
struct Reel: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "reel",
    abstract: "Record system audio and microphone input on macOS.",
    version: ReelVersion.current,
    subcommands: [
      Start.self, Stop.self, Status.self, Last.self, Open.self, Transcribe.self,
      TranscriptionProgress.self, Model.self,
      Version.self, Record.self,
    ]
  )
}

struct Start: ParsableCommand {
  static let configuration = CommandConfiguration(abstract: "Start recording in the background.")
  func run() throws { try Controller().start() }
}

struct Stop: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Stop recording and print the saved file path.")
  func run() throws { print(try Controller().stop()) }
}

struct Status: ParsableCommand {
  static let configuration = CommandConfiguration(abstract: "Show whether a recording is active.")
  func run() throws { print(try Controller().status() ? "recording" : "idle") }
}

struct Last: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Copy the latest recording file, or print its saved transcript path.")

  @Flag(name: .shortAndLong, help: "Print the saved .txt transcript path for the latest recording.")
  var text = false

  func output(recordings: Recordings = Recordings()) throws -> String {
    if text { return try recordings.latestTranscript().path }
    return try recordings.copy().path
  }

  func run() throws { print(try output()) }
}

struct Open: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Open the latest recording in the default app.")
  func run() throws { try Recordings().open() }
}

struct Version: ParsableCommand {
  static let configuration = CommandConfiguration(abstract: "Print the current Reel version.")
  func run() { print(ReelVersion.current) }
}

struct Transcribe: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "text",
    abstract: "Transcribe an audio file into timestamped dialogue entries.",
    discussion: """
      Apple Speech compares Russian and English per chunk unless --language is set.
      Speaker identification is unavailable; entries follow pauses and processing boundaries.
      Apple Speech requires permission and may process audio online.
      With --whisper, whisper.cpp works locally and detects one language per recording.
      Progress goes to stderr; transcript output goes to stdout.
      With --save, save beside the audio and print and copy the transcript path instead.
      Reuses an existing transcript in the requested format unless --force is set.
      """)

  @Argument(help: "Audio file to transcribe. Defaults to the latest completed recording.")
  var file: String?

  @Flag(help: "Print structured JSON instead of text.")
  var json = false

  @Flag(help: "Save beside the audio as .txt or .json and copy the saved path to the clipboard.")
  var save = false

  @Flag(help: "Transcribe again even if a saved transcript already exists.")
  var force = false

  @Flag(help: "Use local whisper.cpp with ~/.reel/models/ggml-base.bin or REEL_WHISPER_MODEL.")
  var whisper = false

  @Option(help: "Use an installed Whisper model (base or large-v3-turbo). Implies --whisper.")
  var model: WhisperModel?

  func validate() throws {
    if model == .silero {
      throw ValidationError(
        "Silero detects speech. Select base or large-v3-turbo for transcription.")
    }
  }

  @Option(help: "Force a language locale, such as ru-RU or en-US.")
  var language: String?

  func input(recordings: Recordings = Recordings()) throws -> URL {
    let url: URL
    if let file = file {
      let path = NSString(string: file).expandingTildeInPath
      url = URL(fileURLWithPath: path).standardizedFileURL
    } else {
      url = try recordings.latest()
    }
    var directory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &directory),
      !directory.boolValue, FileManager.default.isReadableFile(atPath: url.path)
    else { throw SpeechFailure("Cannot read audio file: \(url.path)") }
    return url
  }

  func output(_ transcript: Transcript, from audio: URL, pasteboard: NSPasteboard = .general) throws
    -> String
  {
    let text = try render(transcript, json: json)
    guard save else { return text }
    let destination = audio.deletingPathExtension().appendingPathExtension(json ? "json" : "txt")
    guard destination.standardizedFileURL != audio.standardizedFileURL else {
      throw SpeechFailure("Transcript path would overwrite the audio: \(audio.path)")
    }
    try (text + "\n").write(to: destination, atomically: true, encoding: .utf8)
    return try copyTranscriptPath(destination, pasteboard: pasteboard)
  }

  func copyTranscriptPath(_ destination: URL, pasteboard: NSPasteboard) throws -> String {
    pasteboard.clearContents()
    guard pasteboard.setString(destination.path, forType: .string) else {
      throw SpeechFailure(
        "Transcript saved to \(destination.path), but its path could not be copied to the clipboard"
      )
    }
    return destination.path
  }

  func existingOutput(from audio: URL, pasteboard: NSPasteboard = .general) throws -> String? {
    guard !force else { return nil }
    let destination = audio.deletingPathExtension().appendingPathExtension(json ? "json" : "txt")
    guard destination.standardizedFileURL != audio.standardizedFileURL,
      FileManager.default.fileExists(atPath: destination.path)
    else { return nil }
    let values = try destination.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard values.isRegularFile == true, (values.fileSize ?? 0) > 0 else { return nil }
    // Reading validates access even when --save only returns the path.
    let text = try String(contentsOf: destination, encoding: .utf8)
    let result = save ? try copyTranscriptPath(destination, pasteboard: pasteboard) : text
    writeError(
      "Using existing transcript for \(audio.lastPathComponent): \(destination.path). Skipping recognition. Use --force to transcribe again."
    )
    return result
  }

  func run() async throws {
    let url = try input()
    if let existing = try existingOutput(from: url) {
      print(existing, terminator: existing.hasSuffix("\n") ? "" : "\n")
      return
    }
    let lock = try TranscriptionLock()
    defer { withExtendedLifetime(lock) {} }
    // Another run may have finished between the first cache check and locking.
    if let existing = try existingOutput(from: url) {
      print(existing, terminator: existing.hasSuffix("\n") ? "" : "\n")
      return
    }
    lock.update("Transcribing \(url.lastPathComponent). This may take several minutes.")
    let transcript: Transcript
    if whisper || model != nil {
      transcript = try await Whisper.transcribe(
        url: url, model: model, language: language, lock: lock)
    } else {
      transcript = try await transcribe(
        url: url, languages: language.map { [$0] } ?? ["ru-RU", "en-US"], progress: lock.update)
    }
    print(try output(transcript, from: url))
    writeError("Transcription complete (100%).")
  }
}

struct Record: AsyncParsableCommand {
  static let configuration = CommandConfiguration(commandName: "_record", shouldDisplay: false)
  func run() async throws {
    // Detach from the invoking terminal. All standard handles are redirected by start.
    _ = setsid()
    let paths = Paths()
    var started = false
    var termination: TerminationHandler?
    defer { withExtendedLifetime(termination) {} }
    do {
      try await Daemon(paths: paths) { try NativeSession(destination: $0) }.run {
        try ProtocolMessage(ready: true).write(to: FileHandle.standardOutput)
        started = true
        try FileHandle.standardOutput.close()
        termination = TerminationHandler(paths: paths)
      }
    } catch {
      // Startup failures still have stdout connected to the parent.
      if !started {
        try? ProtocolMessage(error: error.localizedDescription).write(to: FileHandle.standardOutput)
      }
      throw error
    }
  }
}
