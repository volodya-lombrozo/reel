import AVFoundation
import Foundation
import ScreenCaptureKit

struct CaptureError: LocalizedError {
  let message: String
  var errorDescription: String? { message }
}

// Both sources use the host clock. One serial queue preserves their timestamps
// while AVAssetWriter converts their different native formats to AAC tracks.
final class AudioWriter {
  let queue = DispatchQueue(label: "reel.audio")
  let writer: AVAssetWriter
  let system: AVAssetWriterInput
  let microphone: AVAssetWriterInput
  let temporary: URL
  let destination: URL
  private var origin: CMTime?
  private var failure: Error?
  private var systemSamples = 0
  private var microphoneSamples = 0

  init(destination: URL) throws {
    self.destination = destination
    temporary = URL(fileURLWithPath: destination.path + ".capture.mov")
    writer = try AVAssetWriter(outputURL: temporary, fileType: .mov)
    func input(channels: Int) -> AVAssetWriterInput {
      let result = AVAssetWriterInput(
        mediaType: .audio,
        outputSettings: [
          AVFormatIDKey: kAudioFormatMPEG4AAC,
          AVSampleRateKey: 48_000,
          AVNumberOfChannelsKey: channels,
          AVEncoderBitRateKey: channels * 96_000,
        ])
      result.expectsMediaDataInRealTime = true
      return result
    }
    system = input(channels: 2)
    microphone = input(channels: 1)
    for input in [system, microphone] {
      guard writer.canAdd(input) else {
        throw CaptureError(message: "Cannot create audio recording tracks")
      }
      writer.add(input)
    }
  }

  // Called only on queue.
  func append(_ sample: CMSampleBuffer, microphone isMicrophone: Bool) {
    guard failure == nil, CMSampleBufferDataIsReady(sample),
      CMSampleBufferGetNumSamples(sample) > 0
    else { return }
    let time = CMSampleBufferGetPresentationTimeStamp(sample)
    if origin == nil {
      guard writer.startWriting() else {
        failure = writer.error ?? CaptureError(message: "Cannot start audio writer")
        return
      }
      origin = time
      writer.startSession(atSourceTime: time)
    }
    guard let origin, time >= origin else { return }
    let input = isMicrophone ? microphone : system
    guard input.isReadyForMoreMediaData else {
      failure = CaptureError(message: "Audio encoder could not keep up with recording")
      return
    }
    if !input.append(sample) {
      failure = writer.error ?? CaptureError(message: "Cannot write audio samples")
    } else if isMicrophone {
      microphoneSamples += 1
    } else {
      systemSamples += 1
    }
  }

  func finish() async throws {
    let state: (Error?, Int, Int) = queue.sync {
      if origin != nil {
        system.markAsFinished()
        microphone.markAsFinished()
      }
      return (failure, systemSamples, microphoneSamples)
    }
    if let error = state.0 {
      writer.cancelWriting()
      throw error
    }
    guard state.1 + state.2 > 0 else {
      writer.cancelWriting()
      throw CaptureError(
        message: "No audio samples received. Check microphone and screen recording permissions.")
    }
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
      writer.finishWriting { continuation.resume() }
    }
    guard writer.status == .completed else {
      throw writer.error ?? CaptureError(message: "Cannot finish audio recording")
    }
    let asset = AVURLAsset(url: temporary)
    let tracks = try await asset.loadTracks(withMediaType: .audio)
    guard !tracks.isEmpty else { throw CaptureError(message: "Recording contains no audio") }
    let mix = AVMutableAudioMix()
    mix.inputParameters = tracks.map { track in
      let parameter = AVMutableAudioMixInputParameters(track: track)
      // Leave headroom when both sources are loud.
      parameter.setVolume(0.5, at: .zero)
      return parameter
    }
    guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A)
    else {
      throw CaptureError(message: "Cannot create M4A exporter")
    }
    exporter.audioMix = mix
    // The controller reserved this unique filename with exclusive creation.
    try FileManager.default.removeItem(at: destination)
    try await exporter.export(to: destination, as: .m4a)
    try FileManager.default.removeItem(at: temporary)
  }
}

final class Recorder: NSObject, RecordingSession, SCStreamOutput, SCStreamDelegate {
  private let audio: AudioWriter
  private var stream: SCStream?

  init(destination: URL) throws { audio = try AudioWriter(destination: destination) }

  func start() async throws {
    guard await AVCaptureDevice.requestAccess(for: .audio) else {
      throw CaptureError(
        message:
          "Microphone access denied. Enable it in System Settings > Privacy & Security > Microphone."
      )
    }
    let content: SCShareableContent
    do {
      content = try await SCShareableContent.excludingDesktopWindows(
        false, onScreenWindowsOnly: true)
    } catch {
      throw CaptureError(
        message:
          "Screen and system audio access denied or unavailable. Enable your terminal or Raycast in System Settings > Privacy & Security > Screen & System Audio Recording. \(error.localizedDescription)"
      )
    }
    guard let display = content.displays.first else {
      throw CaptureError(message: "No display available for system audio capture")
    }
    let filter = SCContentFilter(display: display, excludingWindows: [])
    let configuration = SCStreamConfiguration()
    configuration.capturesAudio = true
    configuration.captureMicrophone = true
    configuration.excludesCurrentProcessAudio = false
    configuration.sampleRate = 48_000
    configuration.channelCount = 2
    // No screen frames are written or delivered to the application.
    configuration.width = 2
    configuration.height = 2
    configuration.minimumFrameInterval = CMTime(seconds: 1, preferredTimescale: 600)
    let capture = SCStream(filter: filter, configuration: configuration, delegate: self)
    try capture.addStreamOutput(self, type: .audio, sampleHandlerQueue: audio.queue)
    try capture.addStreamOutput(self, type: .microphone, sampleHandlerQueue: audio.queue)
    stream = capture
    try await capture.startCapture()
  }

  func stop() async throws {
    try await stream?.stopCapture()
    try await audio.finish()
  }

  func stream(
    _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
    of type: SCStreamOutputType
  ) {
    if type == .audio || type == .microphone {
      audio.append(sampleBuffer, microphone: type == .microphone)
    }
  }

  func stream(_ stream: SCStream, didStopWithError error: Error) {
    writeError(
      "Recording interrupted: \(error.localizedDescription). Temporary audio: \(audio.temporary.path)"
    )
    exit(1)
  }
}
