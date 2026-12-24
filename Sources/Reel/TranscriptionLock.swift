import Darwin
import Foundation

// Keep the file in place: unlinking it could let another process lock a different inode.
final class TranscriptionLock {
  private let paths: Paths
  private let descriptor: Int32
  private var engine: String?

  init(paths: Paths = Paths()) throws {
    self.paths = paths
    try paths.prepare()
    let descriptor = open(
      paths.transcriptionLock.path,
      O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard descriptor >= 0 else { throw posixError("open transcription lock") }
    guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
      let error =
        errno == EWOULDBLOCK
        ? SpeechFailure(
          "A transcription is already running. Run 'reel progress' to check its status.")
          as Error
        : posixError("lock transcription")
      Darwin.close(descriptor)
      throw error
    }
    self.descriptor = descriptor
  }

  func begin(_ url: URL, using engine: String) {
    update("Transcribing \(url.lastPathComponent) with \(engine).")
    self.engine = engine
  }

  func update(_ message: String) {
    writeError(message)
    let snapshot = engine.map { "\($0) | \(message)" } ?? message
    // Monitoring failures should never interrupt speech recognition.
    try? Data(snapshot.utf8).write(to: paths.transcriptionProgress, options: .atomic)
  }

  deinit {
    try? FileManager.default.removeItem(at: paths.transcriptionProgress)
    _ = flock(descriptor, LOCK_UN)
    Darwin.close(descriptor)
  }
}
