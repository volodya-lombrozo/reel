import ArgumentParser
import Testing

@testable import Reel

struct CLITests {
  @Test(arguments: ["start", "stop", "status", "last", "open", "version"])
  func parsesCommands(name: String) throws {
    let command = try Reel.parseAsRoot([name])
    switch name {
    case "start": #expect(command is Start)
    case "stop": #expect(command is Stop)
    case "status": #expect(command is Status)
    case "last": #expect(command is Last)
    case "open": #expect(command is Open)
    default: #expect(command is Version)
    }
  }

  @Test(arguments: ["start", "stop", "status", "last", "open", "version"])
  func rejectsExtraArguments(name: String) {
    #expect(throws: (any Error).self) { try Reel.parseAsRoot([name, "extra"]) }
    #expect(throws: (any Error).self) { try Reel.parseAsRoot([name, "--source", "mic"]) }
  }

  @Test func publicHelp() {
    #expect(Reel.helpMessage().contains("start"))
    #expect(!Reel.helpMessage().contains("_record"))
  }
}
