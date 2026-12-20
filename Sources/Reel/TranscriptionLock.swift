import Darwin
import Foundation

// Keep the file in place: unlinking it could let another process lock a different inode.
final class TranscriptionLock {
  private var descriptor: Int32 = -1

  init(paths: Paths = Paths()) throws {
    try paths.prepare()
    let descriptor = open(
      paths.state.appendingPathComponent("transcription.lock").path,
      O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard descriptor >= 0 else { throw posixError("open transcription lock") }
    guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
      let error =
        errno == EWOULDBLOCK
        ? SpeechFailure(
          "A transcription is already running. Wait for it to finish before retrying.")
          as Error
        : posixError("lock transcription")
      Darwin.close(descriptor)
      throw error
    }
    self.descriptor = descriptor
  }

  deinit {
    if descriptor >= 0 { Darwin.close(descriptor) }
  }
}
