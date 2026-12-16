import AVFoundation
import Foundation

func check(_ condition: Bool, _ message: String) throws {
    if !condition { throw CaptureError(message: message) }
}

// Generate two distinct tones without requesting any capture permissions.
func sample(frame: Int, channels: Int, frequency: Double) throws -> CMSampleBuffer {
    let count = 1024
    let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: AVAudioChannelCount(channels))!
    let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
    pcm.frameLength = AVAudioFrameCount(count)
    for channel in 0..<channels {
        for index in 0..<count {
            pcm.floatChannelData![channel][index] = Float(0.3 * sin(2 * .pi * frequency * Double(frame + index) / 48_000))
        }
    }
    var description: CMAudioFormatDescription?
    var asbd = format.streamDescription.pointee
    try check(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &description) == noErr, "Audio format creation failed")
    var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000), presentationTimeStamp: CMTime(value: Int64(frame) + 48_000 * 1000, timescale: 48_000), decodeTimeStamp: .invalid)
    var buffer: CMSampleBuffer?
    try check(CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: description!, sampleCount: count, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &buffer) == noErr, "Sample creation failed")
    try check(CMSampleBufferSetDataBufferFromAudioBufferList(buffer!, blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0, bufferList: pcm.audioBufferList) == noErr, "Sample data creation failed")
    CMSampleBufferSetDataReady(buffer!)
    return buffer!
}

@main
struct AudioTest {
    static func main() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for microphoneOnly in [false, true] {
            let path = directory.appendingPathComponent(microphoneOnly ? "mic.m4a" : "mixed.m4a")
            FileManager.default.createFile(atPath: path.path, contents: nil)
            let audio = try AudioWriter(destination: path)
            for frame in stride(from: 0, to: 48_000, by: 1024) {
                let system = try sample(frame: frame, channels: 2, frequency: 440)
                let microphone = try sample(frame: frame, channels: 1, frequency: 880)
                audio.queue.sync {
                    if !microphoneOnly { audio.append(system, microphone: false) }
                    if microphoneOnly || frame >= 10_240 { audio.append(microphone, microphone: true) }
                }
                // Exercise the real-time encoder at its intended cadence.
                try await Task.sleep(nanoseconds: 22_000_000)
            }
            try await audio.finish()
            let asset = AVURLAsset(url: path)
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            try check(tracks.count == 1, "Expected one mixed audio track")
            let duration = try await asset.load(.duration).seconds
            try check(duration > 0.9 && duration < 1.2, "Unexpected recording duration: \(duration)")
            let file = try AVAudioFile(forReading: path)
            let pcm = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
            try file.read(into: pcm)
            func energy(_ frequency: Double, count: Int? = nil) -> Double {
                let length = min(count ?? Int(pcm.frameLength), Int(pcm.frameLength))
                var real = 0.0
                var imaginary = 0.0
                let samples = pcm.floatChannelData![0]
                for index in 0..<length {
                    let angle = 2 * Double.pi * frequency * Double(index) / file.processingFormat.sampleRate
                    real += Double(samples[index]) * cos(angle)
                    imaginary += Double(samples[index]) * sin(angle)
                }
                return hypot(real, imaginary) / Double(length)
            }
            try check(energy(880) > 0.03, "Microphone tone missing from export")
            if !microphoneOnly {
                try check(energy(440) > 0.03, "System audio tone missing from export")
                try check(energy(880, count: 4096) < 0.01, "Microphone timestamps were not preserved")
            }
            try check(!FileManager.default.fileExists(atPath: audio.temporary.path), "Temporary recording was not removed")
        }
        print("Audio tests passed: both sources mixed, timestamps preserved, silent source supported, duration and cleanup verified")
    }
}
