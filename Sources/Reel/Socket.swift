import Darwin
import Foundation

func posixError(_ operation: String) -> NSError {
  let code = errno
  return NSError(
    domain: NSPOSIXErrorDomain, code: Int(code),
    userInfo: [
      NSLocalizedDescriptionKey: "\(operation): \(String(cString: strerror(code)))"
    ])
}

// Newline-delimited JSON is shared by startup acknowledgement and socket replies.
struct ProtocolMessage: Codable {
  var ready: Bool = false
  var active: Bool = false
  var path: String = ""
  var error: String = ""

  private enum CodingKeys: String, CodingKey { case ready, active, path, error }

  init(ready: Bool = false, active: Bool = false, path: String = "", error: String = "") {
    self.ready = ready
    self.active = active
    self.path = path
    self.error = error
  }

  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    ready = try values.decodeIfPresent(Bool.self, forKey: .ready) ?? false
    active = try values.decodeIfPresent(Bool.self, forKey: .active) ?? false
    path = try values.decodeIfPresent(String.self, forKey: .path) ?? ""
    error = try values.decodeIfPresent(String.self, forKey: .error) ?? ""
  }

  func encodedLine() throws -> Data {
    var data = try JSONEncoder().encode(self)
    data.append(10)
    return data
  }

  func write(to handle: FileHandle) throws {
    try handle.write(contentsOf: encodedLine())
  }

  func checked() throws -> Self {
    if !error.isEmpty { throw CaptureError(message: error) }
    return self
  }
}

final class LocalSocket {
  private var descriptor: Int32
  private var ownedPath: String?

  private init(descriptor: Int32, timeoutSeconds: Int = 300) throws {
    self.descriptor = descriptor
    var enabled: Int32 = 1
    guard
      setsockopt(
        descriptor, SOL_SOCKET, SO_NOSIGPIPE, &enabled,
        socklen_t(MemoryLayout.size(ofValue: enabled))) == 0
    else {
      Darwin.close(descriptor)
      throw posixError("configure socket")
    }
    var timeout = timeval(tv_sec: timeoutSeconds, tv_usec: 0)
    _ = setsockopt(
      descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout)))
    _ = setsockopt(
      descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout.size(ofValue: timeout)))
    _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
  }

  convenience init(path: String, listening: Bool = false) throws {
    let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    guard descriptor >= 0 else { throw posixError("create socket") }
    try self.init(descriptor: descriptor)
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    let bytes = Array(path.utf8CString)
    guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else {
      throw CaptureError(message: "Recording control socket path is too long: \(path)")
    }
    withUnsafeMutableBytes(of: &address.sun_path) { raw in
      raw.copyBytes(from: bytes.map { UInt8(bitPattern: $0) })
    }
    let result = withUnsafePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        if listening {
          return Darwin.bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
        return Darwin.connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    guard result == 0 else {
      throw posixError(listening ? "bind recorder socket" : "connect to recorder")
    }
    if listening {
      ownedPath = path
      guard chmod(path, 0o600) == 0, Darwin.listen(descriptor, 8) == 0 else {
        throw posixError("listen on recorder socket")
      }
    }
  }

  func accept() throws -> LocalSocket {
    while true {
      let client = Darwin.accept(descriptor, nil, nil)
      if client >= 0 { return try LocalSocket(descriptor: client, timeoutSeconds: 5) }
      if errno != EINTR { throw posixError("accept recorder connection") }
    }
  }

  func readLine() throws -> Data {
    var data = Data()
    while data.count < 65_536 {
      var byte: UInt8 = 0
      let count = Darwin.read(descriptor, &byte, 1)
      if count == 1 {
        if byte == 10 { return data }
        data.append(byte)
      } else if count == 0 {
        throw CaptureError(message: "Recorder connection closed unexpectedly")
      } else if errno != EINTR {
        throw posixError("read recorder response")
      }
    }
    throw CaptureError(message: "Recorder message is too large")
  }

  func send(_ data: Data) throws {
    try data.withUnsafeBytes { raw in
      var offset = 0
      while offset < raw.count {
        let count = Darwin.write(
          descriptor, raw.baseAddress!.advanced(by: offset), raw.count - offset)
        if count > 0 {
          offset += count
        } else if errno != EINTR {
          throw posixError("write recorder request")
        }
      }
    }
  }

  func reply(_ message: ProtocolMessage) throws {
    try send(message.encodedLine())
  }

  func close(unlinkPath: Bool = true) {
    if descriptor >= 0 {
      Darwin.close(descriptor)
      descriptor = -1
    }
    if let path = ownedPath {
      if unlinkPath { unlink(path) }
      ownedPath = nil
    }
  }

  deinit { close() }
}
