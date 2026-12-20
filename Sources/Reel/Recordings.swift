import AppKit
import Foundation

struct Recordings {
  var paths = Paths()

  // During capture the reserved M4A is empty; during export its MOV companion
  // still exists. Neither is a completed recording that can be opened or copied.
  func latest() throws -> URL {
    let manager = FileManager.default
    let keys: Set<URLResourceKey> = [
      .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey,
    ]
    let files: [URL]
    do {
      files = try manager.contentsOfDirectory(
        at: paths.recordings, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
    } catch let error as NSError
      where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError
    {
      throw CaptureError(message: "No completed recordings found in \(paths.recordings.path)")
    }
    var candidates: [(url: URL, date: Date)] = []
    for file in files where file.pathExtension.lowercased() == "m4a" {
      let values = try file.resourceValues(forKeys: keys)
      guard values.isRegularFile == true, values.isSymbolicLink != true,
        (values.fileSize ?? 0) > 0,
        !manager.fileExists(atPath: file.path + ".capture.mov")
      else { continue }
      candidates.append((file, values.contentModificationDate ?? .distantPast))
    }
    guard
      let latest = candidates.max(by: {
        if $0.date == $1.date { return $0.url.lastPathComponent < $1.url.lastPathComponent }
        return $0.date < $1.date
      })
    else {
      throw CaptureError(message: "No completed recordings found in \(paths.recordings.path)")
    }
    return latest.url
  }

  func latestTranscript() throws -> URL {
    let transcript = try latest().deletingPathExtension().appendingPathExtension("txt")
    var directory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: transcript.path, isDirectory: &directory),
      !directory.boolValue, FileManager.default.isReadableFile(atPath: transcript.path)
    else {
      throw CaptureError(
        message: "No readable text transcript at \(transcript.path). Run reel text --save first.")
    }
    return transcript
  }

  @discardableResult
  func copy(pasteboard: NSPasteboard = .general) throws -> URL {
    let file = try latest()
    pasteboard.clearContents()
    guard pasteboard.writeObjects([file as NSURL]) else {
      throw CaptureError(message: "Cannot copy the recording file to the clipboard")
    }
    return file
  }

  func open(using launch: (URL) -> Bool = { NSWorkspace.shared.open($0) }) throws {
    let file = try latest()
    guard launch(file) else {
      throw CaptureError(message: "Cannot open recording: \(file.path)")
    }
  }
}
