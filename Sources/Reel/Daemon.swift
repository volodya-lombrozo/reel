import Darwin
import Foundation

protocol RecordingSession {
  func start() async throws
  func stop() async throws
}

struct NativeSession: RecordingSession {
  let recorder: Recorder
  init(destination: URL) throws {
    recorder = Recorder(audio: try AudioWriter(destination: destination))
  }
  func start() async throws { try await recorder.start() }
  func stop() async throws { try await recorder.stop() }
}

struct Daemon {
  let paths: Paths
  let capture: (URL) throws -> RecordingSession

  func run(ready: () throws -> Void) async throws {
    try paths.prepare()
    let lock = try RecordingLock(paths: paths)
    // Release explicitly; async stack frames can retain objects after a thrown error.
    defer { lock.release() }
    if unlink(paths.socket) != 0 && errno != ENOENT {
      throw posixError("remove stale recorder socket")
    }
    try FileManager.default.createDirectory(
      at: paths.recordings, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
    let destination = paths.recordings.appendingPathComponent(
      "\(formatter.string(from: Date()))-\(UUID().uuidString.prefix(8)).m4a")
    let descriptor = open(destination.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
    guard descriptor >= 0 else { throw posixError("reserve recording filename") }
    Darwin.close(descriptor)
    var started = false
    defer {
      if !started {
        try? FileManager.default.removeItem(at: destination)
        try? FileManager.default.removeItem(atPath: destination.path + ".capture.mov")
      }
    }
    let session = try capture(destination)
    try await session.start()
    let listener: LocalSocket
    do {
      listener = try LocalSocket(path: paths.socket, listening: true)
      try ready()
    } catch {
      try? await session.stop()
      throw error
    }
    started = true
    while true {
      let client = try await Task.detached { try listener.accept() }.value
      let command: String
      do { command = String(decoding: try client.readLine(), as: UTF8.self) } catch { continue }
      switch command {
      case "status":
        try? client.reply(ProtocolMessage(active: true))
      case "stop":
        do {
          try await session.stop()
          // The caller must be able to start again immediately after receiving this reply.
          listener.close()
          lock.release()
          try client.reply(ProtocolMessage(path: destination.path))
        } catch {
          try? client.reply(ProtocolMessage(error: error.localizedDescription))
          throw error
        }
        return
      default:
        try? client.reply(ProtocolMessage(error: "Unknown recorder command"))
      }
    }
  }
}
