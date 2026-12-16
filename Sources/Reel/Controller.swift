import Darwin
import Foundation
import MachO

struct Paths {
  let home: URL
  init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }
  var state: URL { home.appendingPathComponent(".reel", isDirectory: true) }
  var socket: String { state.appendingPathComponent("control.sock").path }
  var recordings: URL { home.appendingPathComponent("Movies/Reel", isDirectory: true) }
  var log: URL { state.appendingPathComponent("recorder.log") }

  func prepare() throws {
    try FileManager.default.createDirectory(
      at: state, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
  }
}

struct Controller {
  var paths = Paths()
  var executableOverride: URL?

  func request(_ command: String) throws -> ProtocolMessage {
    let socket = try LocalSocket(path: paths.socket)
    try socket.send(Data((command + "\n").utf8))
    return try JSONDecoder().decode(ProtocolMessage.self, from: socket.readLine()).checked()
  }

  func start() throws {
    try paths.prepare()
    var size: UInt32 = 0
    _NSGetExecutablePath(nil, &size)
    var name = [CChar](repeating: 0, count: Int(size))
    guard _NSGetExecutablePath(&name, &size) == 0 else {
      throw CaptureError(message: "Cannot locate the Reel executable")
    }
    let executable = URL(fileURLWithPath: String(cString: name)).resolvingSymlinksInPath()
    let logFD = open(paths.log.path, O_CREAT | O_WRONLY | O_APPEND, 0o600)
    guard logFD >= 0 else { throw posixError("open recorder log") }
    let log = FileHandle(fileDescriptor: logFD, closeOnDealloc: true)
    let pipe = Pipe()
    let process = Process()
    process.executableURL = executableOverride ?? executable
    process.arguments = ["_record"]
    process.standardOutput = pipe
    process.standardError = log
    process.standardInput = FileHandle.nullDevice
    try process.run()
    try pipe.fileHandleForWriting.close()
    var data = Data()
    while true {
      let next = try pipe.fileHandleForReading.read(upToCount: 1) ?? Data()
      guard !next.isEmpty else {
        process.waitUntilExit()
        throw CaptureError(message: "Recorder failed to start. See \(paths.log.path)")
      }
      if next[0] == 10 { break }
      data.append(next)
      guard data.count < 65_536 else {
        throw CaptureError(message: "Invalid recorder startup response")
      }
    }
    try pipe.fileHandleForReading.close()
    let response = try JSONDecoder().decode(ProtocolMessage.self, from: data).checked()
    guard response.ready else { throw CaptureError(message: "Recorder did not become ready") }
  }

  func stop() throws -> String { try request("stop").path }

  func status() throws -> Bool {
    do { return try request("status").active } catch let error as NSError
      where error.domain == NSPOSIXErrorDomain
      && [ENOENT, ECONNREFUSED].contains(Int32(error.code))
    {
      return false
    }
  }
}

final class RecordingLock {
  private var descriptor: Int32
  init(paths: Paths) throws {
    descriptor = open(
      paths.state.appendingPathComponent("recording.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600
    )
    guard descriptor >= 0 else { throw posixError("open recording lock") }
    guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
      Darwin.close(descriptor)
      descriptor = -1
      throw CaptureError(message: "A recording is already running or starting")
    }
  }
  func release() {
    if descriptor >= 0 {
      Darwin.close(descriptor)
      descriptor = -1
    }
  }
  deinit { release() }
}
