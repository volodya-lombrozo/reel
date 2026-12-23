import Darwin
import Foundation

// Keep the file in place: unlinking it could let another process lock a different inode.
final class TranscriptionLock {
  private let paths: Paths
  private var descriptor: Int32 = -1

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

  func update(_ message: String) {
    writeError(message)
    // Monitoring failures should never interrupt speech recognition.
    try? Data(message.utf8).write(to: paths.transcriptionProgress, options: .atomic)
  }

  deinit {
    if descriptor >= 0 {
      try? FileManager.default.removeItem(at: paths.transcriptionProgress)
      _ = flock(descriptor, LOCK_UN)
      Darwin.close(descriptor)
    }
  }
}
