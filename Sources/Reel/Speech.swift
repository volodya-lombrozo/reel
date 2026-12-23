import AVFoundation
import Foundation
import Speech

struct SpeechFailure: LocalizedError {
  let message: String
  var errorDescription: String? { message }
  init(_ message: String) { self.message = message }
}

final class Recognition {
  private let lock = NSLock()
  private var completed = false
  private var task: SFSpeechRecognitionTask?
  private var timer: DispatchWorkItem?
  private var recognizer: SFSpeechRecognizer?
  private var continuation: CheckedContinuation<Candidate, Error>?
  private let language: String

  init(language: String) { self.language = language }

  private func finish(_ result: Result<Candidate, Error>) {
    lock.lock()
    guard !completed else {
      lock.unlock()
      return
    }
    completed = true
    let continuation = self.continuation
    self.continuation = nil
    let task = self.task
    self.task = nil
    timer?.cancel()
    timer = nil
    lock.unlock()
    task?.cancel()
    continuation?.resume(with: result)
  }

  func run(url: URL) async throws -> Candidate {
    try await withCheckedThrowingContinuation { continuation in
      self.continuation = continuation
      guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language)),
        recognizer.isAvailable
      else {
        finish(.failure(SpeechFailure("Speech recognition is unavailable for \(language).")))
        return
      }
      self.recognizer = recognizer
      let request = SFSpeechURLRecognitionRequest(url: url)
      request.shouldReportPartialResults = false
      request.taskHint = .dictation
      let timeout = DispatchWorkItem { [self] in
        finish(.failure(SpeechFailure("Speech recognition timed out for \(language).")))
      }
      timer = timeout
      DispatchQueue.global().asyncAfter(deadline: .now() + 90, execute: timeout)
      let task = recognizer.recognitionTask(with: request) { [self] result, error in
        if let result = result, result.isFinal {
          finish(
            .success(
              Candidate(
                language: language,
                words: result.bestTranscription.segments.map {
                  Word(
                    text: $0.substring, start: $0.timestamp, duration: $0.duration,
                    confidence: Double($0.confidence))
                })))
        } else if let error = error {
          let detail = error as NSError
          if detail.domain == "kAFAssistantErrorDomain" && detail.code == 1110 {
            finish(.success(Candidate(language: language, words: [])))
          } else {
            finish(.failure(error))
          }
        }
      }
      lock.lock()
      if completed {
        lock.unlock()
        task.cancel()
      } else {
        self.task = task
        lock.unlock()
      }
    }
  }
}

func authorize() async throws {
  let status = await withCheckedContinuation { continuation in
    SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
  }
  guard status == .authorized else {
    throw SpeechFailure("Allow Reel in System Settings > Privacy & Security > Speech Recognition.")
  }
}

func transcribe(url: URL, languages: [String], progress: (String) -> Void) async throws
  -> Transcript
{
  let supported = Set(SFSpeechRecognizer.supportedLocales().map(\.identifier))
  for language in languages where !supported.contains(language) {
    throw SpeechFailure("Unsupported language locale: \(language)")
  }
  let asset = AVURLAsset(url: url)
  let duration = try await asset.load(.duration).seconds
  guard duration.isFinite, duration > 0,
    !(try await asset.loadTracks(withMediaType: .audio)).isEmpty
  else { throw SpeechFailure("The file has no readable audio.") }
  try await authorize()
  let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: temporary) }
  var entries: [Dialogue] = []
  // Apple Speech requests are kept below one minute. Boundaries can split words or turns.
  for start in stride(from: 0.0, to: duration, by: 50.0) {
    let end = min(start + 50, duration)
    let chunk: URL
    if duration <= 50 {
      chunk = url
    } else {
      chunk = temporary.appendingPathComponent("\(Int(start)).m4a")
      guard
        let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A)
      else { throw SpeechFailure("Cannot prepare audio for recognition.") }
      exporter.timeRange = CMTimeRange(
        start: CMTime(seconds: start, preferredTimescale: 48000),
        end: CMTime(seconds: end, preferredTimescale: 48000))
      try await exporter.export(to: chunk, as: .m4a)
    }
    var candidates: [Candidate] = []
    var failures: [String] = []
    for (index, language) in languages.enumerated() {
      let processed = start + (end - start) * Double(index) / Double(languages.count)
      let percent = min(99, Int(processed / duration * 100))
      progress(
        "Progress: \(percent)% - Recognizing \(timestamp(start))-\(timestamp(end)) [\(language)]..."
      )
      do { candidates.append(try await Recognition(language: language).run(url: chunk)) } catch {
        failures.append("\(language): \(error.localizedDescription)")
      }
    }
    for failure in failures { writeError("Warning: \(failure)") }
    guard
      let best = candidates.filter({ !$0.words.isEmpty }).max(by: { $0.confidence < $1.confidence })
    else {
      if !candidates.isEmpty && failures.isEmpty {
        writeError("No speech at \(timestamp(start)); skipping silent chunk.")
        continue
      }
      throw SpeechFailure(
        "No speech recognized at \(timestamp(start)). \(failures.joined(separator: "; "))")
    }
    if best.confidence < 0.5 {
      writeError("Warning: low recognition confidence at \(timestamp(start)).")
    }
    entries.append(contentsOf: dialogue(from: best, offset: start))
  }
  guard !entries.isEmpty else { throw SpeechFailure("No speech recognized in this recording.") }
  return Transcript(source: url.path, duration: duration, dialogue: entries)
}
