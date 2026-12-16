import Darwin
import Foundation
import Testing

@testable import Reel

// Async tests use a fake session and private sockets, never live audio capture.
struct ControllerTests {
  func temporaryPaths() throws -> Paths {
    let url = URL(fileURLWithPath: "/tmp/reel-tests-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return Paths(home: url)
  }

  func request(_ controller: Controller, _ command: String) async throws -> ProtocolMessage {
    try await Task.detached { try controller.request(command) }.value
  }

  @Test func lifecycleAndRestart() async throws {
    let paths = try temporaryPaths()
    defer { try? FileManager.default.removeItem(at: paths.home) }
    let controller = Controller(paths: paths)
    #expect(try !controller.status())
    var previous: String?
    for _ in 0..<2 {
      let pair = AsyncStream<Void>.makeStream()
      let daemon = Daemon(paths: paths) { FakeSession(destination: $0) }
      let task = Task {
        defer { pair.continuation.finish() }
        try await daemon.run {
          pair.continuation.yield(())
          pair.continuation.finish()
        }
      }
      for await _ in pair.stream { break }
      #expect(try await request(controller, "status").active)
      #expect(throws: (any Error).self) { try RecordingLock(paths: paths) }
      do {
        _ = try await request(controller, "unknown")
        Issue.record("Expected unknown-command error")
      } catch { #expect(error.localizedDescription == "Unknown recorder command") }
      let result = try await request(controller, "stop")
      #expect(result.path.hasPrefix(paths.recordings.path))
      #expect(try String(contentsOfFile: result.path, encoding: .utf8) == "test audio")
      #expect(result.path != previous)
      previous = result.path
      try await task.value
      #expect(try !controller.status())
    }
    #expect(throws: (any Error).self) { try controller.stop() }
  }

  @Test func startupFailureCleansFilesAndLock() async throws {
    let paths = try temporaryPaths()
    defer { try? FileManager.default.removeItem(at: paths.home) }
    let daemon = Daemon(paths: paths) { FakeSession(destination: $0, failure: true) }
    do {
      try await daemon.run { Issue.record("A failed capture must not report readiness") }
      Issue.record("Expected startup failure")
    } catch { #expect(error.localizedDescription == "microphone access denied") }
    #expect(try FileManager.default.contentsOfDirectory(atPath: paths.recordings.path).isEmpty)
    #expect(try !Controller(paths: paths).status())
    _ = try RecordingLock(paths: paths)
  }

  @Test func staleSocketIsIdle() throws {
    let paths = try temporaryPaths()
    defer { try? FileManager.default.removeItem(at: paths.home) }
    try paths.prepare()
    // Preserve the pathname while closing the socket to simulate a crashed daemon.
    let listener = try LocalSocket(path: paths.socket, listening: true)
    listener.close(unlinkPath: false)
    #expect(try !Controller(paths: paths).status())
  }

  @Test(arguments: [false, true])
  func startupAcknowledgement(denied: Bool) throws {
    let paths = try temporaryPaths()
    defer { try? FileManager.default.removeItem(at: paths.home) }
    let script = paths.home.appendingPathComponent("recorder")
    let response = denied ? "{\"error\":\"microphone access denied\"}" : "{\"ready\":true}"
    let contents = "#!/bin/sh\n[ \"$1\" = _record ] || exit 2\nprintf '%s\\n' '\(response)'\n"
    try Data(contents.utf8).write(to: script)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
    let controller = Controller(paths: paths, executableOverride: script)
    if denied {
      #expect(throws: (any Error).self) { try controller.start() }
    } else {
      try controller.start()
    }
  }

  @Test func protocolErrorsPropagate() throws {
    let home = try temporaryPaths().home
    defer { try? FileManager.default.removeItem(at: home) }
    try Data().write(to: home.appendingPathComponent(".reel"))
    #expect(throws: (any Error).self) { try Controller(paths: Paths(home: home)).status() }
    #expect(throws: (any Error).self) {
      try ProtocolMessage(error: "capture interrupted").checked()
    }
  }
}

private struct FakeSession: RecordingSession {
  let destination: URL
  var failure = false
  func start() async throws {
    if failure { throw CaptureError(message: "microphone access denied") }
  }
  func stop() async throws { try Data("test audio".utf8).write(to: destination) }
}
