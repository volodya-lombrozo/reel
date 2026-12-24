import AVFoundation
import Accelerate
import CWhisper
import Foundation

enum Whisper {
  static func transcribe(
    url: URL, model: WhisperModel?, language: String?, detectSpeech: Bool, lock: TranscriptionLock
  )
    async throws -> Transcript
  {
    let selection = WhisperSelection(requested: model)
    let path = selection.path
    guard FileManager.default.isReadableFile(atPath: path) else {
      throw SpeechFailure(
        "Cannot read \(path). Run 'reel model install \((selection.model ?? .base).rawValue)' or check REEL_WHISPER_MODEL."
      )
    }
    let code =
      language?.lowercased().components(separatedBy: CharacterSet(charactersIn: "-_")).first
      ?? "auto"
    guard code == "auto" || whisper_lang_id(code) >= 0 else {
      throw SpeechFailure("Unsupported Whisper language: \(code)")
    }
    let vad = WhisperModel.silero.file().path
    let useSilero = detectSpeech && FileManager.default.isReadableFile(atPath: vad)
    lock.begin(
      url,
      using: "Whisper \(selection.name) (\(useSilero ? "Silero enabled" : "voice detection off"))")
    lock.update("Progress: 0% - Preparing audio for whisper.cpp")
    var samples = try await audio(url)
    whisper_log_set(
      { level, text, _ in
        if level == GGML_LOG_LEVEL_ERROR, let text { writeError(String(cString: text)) }
      }, nil)
    guard let context = whisper_init_from_file_with_params(path, whisper_context_default_params())
    else {
      throw SpeechFailure("Cannot load Whisper model at \(path).")
    }
    defer { whisper_free(context) }
    var params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
    params.greedy.best_of = 1
    params.print_progress = false
    params.print_realtime = false
    params.print_timestamps = false
    params.vad = useSilero
    if params.vad {
      if prepareForDetection(&samples) {
        // Keep soft syllables near the detected speech boundaries.
        params.vad_params.speech_pad_ms = 250
      }
      lock.update("Progress: 0% - Detecting speech with Silero")
    }
    params.progress_callback = { _, _, percent, data in
      guard let data else { return }
      let worker = Unmanaged<TranscriptionLock>.fromOpaque(data).takeUnretainedValue()
      worker.update("Progress: \(min(99, percent))% - Transcribing with whisper.cpp")
    }
    // whisper_full is synchronous. Keep all borrowed pointers alive through its final callback.
    let status = withExtendedLifetime(lock) {
      code.withCString { language in
        vad.withCString { detector in
          params.language = language
          params.vad_model_path = detector
          params.progress_callback_user_data = Unmanaged.passUnretained(lock).toOpaque()
          return whisper_full(context, params, samples, Int32(samples.count))
        }
      }
    }
    guard status == 0 else { throw SpeechFailure("Whisper transcription failed (\(status)).") }
    let duration = Double(samples.count) / 16000
    let count = whisper_full_n_segments(context)
    guard count > 0, let detected = whisper_lang_str(whisper_full_lang_id(context)) else {
      throw SpeechFailure("Whisper recognized no speech.")
    }
    let locale = String(cString: detected)
    let entries = (0..<count).compactMap { index in
      segment(
        text: String(cString: whisper_full_get_segment_text(context, index)),
        from: whisper_full_get_segment_t0(context, index),
        to: whisper_full_get_segment_t1(context, index),
        duration: duration, language: locale)
    }
    guard !entries.isEmpty else { throw SpeechFailure("Whisper recognized no speech.") }
    return Transcript(
      source: url.path, duration: duration, dialogue: entries,
      segmentation: "whisper.cpp segments; not verified speaker turns",
      languageSelection: code == "auto"
        ? "whisper.cpp detection for the recording" : "user-selected language")
  }

  static func segment(text: String, from: Int64, to: Int64, duration: Double, language: String)
    -> Dialogue?
  {
    // Whisper timestamps are in hundredths of a second.
    let start = max(0, Double(from) / 100)
    let end = min(duration, Double(to) / 100)
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, start < end else { return nil }
    return Dialogue(start: start, end: end, language: language, text: trimmed, confidence: nil)
  }

  // Raise quiet recordings in memory before Silero decides which speech to keep.
  // Leave near-silence alone and cap gain to avoid amplifying background noise excessively.
  static func prepareForDetection(_ samples: inout [Float]) -> Bool {
    guard !samples.isEmpty else { return false }
    let peak = vDSP.maximumMagnitude(samples)
    guard peak >= 0.001, peak < 0.1 else { return false }
    let gain = min(32, 0.5 / peak)
    vDSP.multiply(gain, samples, result: &samples)
    return true
  }

  static func audio(_ url: URL) async throws -> [Float] {
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
      throw SpeechFailure("The file has no readable audio.")
    }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
      ])
    reader.add(output)
    guard reader.startReading() else { throw reader.error ?? SpeechFailure("Cannot decode audio.") }
    var samples: [Float] = []
    while let buffer = output.copyNextSampleBuffer() {
      guard let block = CMSampleBufferGetDataBuffer(buffer) else {
        throw SpeechFailure("Missing audio data.")
      }
      let bytes = CMBlockBufferGetDataLength(block)
      let frames = bytes / MemoryLayout<Float>.stride
      guard frames > 0, bytes % MemoryLayout<Float>.stride == 0 else {
        throw SpeechFailure("Invalid PCM buffer.")
      }
      guard frames <= Int(Int32.max) - samples.count else {
        throw SpeechFailure("Audio is too long for Whisper.")
      }
      let offset = samples.count
      samples.append(contentsOf: repeatElement(0, count: frames))
      let status = samples.withUnsafeMutableBufferPointer {
        CMBlockBufferCopyDataBytes(
          block, atOffset: 0, dataLength: bytes, destination: $0.baseAddress!.advanced(by: offset))
      }
      guard status == noErr else { throw SpeechFailure("Cannot read audio samples.") }
    }
    guard reader.status == .completed, !samples.isEmpty else {
      throw reader.error ?? SpeechFailure("No audio decoded.")
    }
    return samples
  }
}
