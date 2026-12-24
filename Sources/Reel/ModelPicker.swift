import Darwin
import Foundation

struct ModelPicker {
  enum Key: Equatable {
    case up, down, accept, cancel, backspace, clear
    case type(Character)
    case ignore
  }

  private let choices: [WhisperModel]
  private let current: WhisperModel?
  private(set) var query = ""
  private(set) var matches: [WhisperModel]
  private var index: Int

  init(choices: [WhisperModel], current: WhisperModel? = nil) {
    self.choices = choices
    self.current = current
    matches = choices
    index = current.flatMap { choices.firstIndex(of: $0) } ?? 0
  }

  var selected: WhisperModel? { matches.isEmpty ? nil : matches[index] }

  mutating func move(_ key: Key) {
    switch key {
    case .up, .down:
      guard !matches.isEmpty else { return }
      index = (index + matches.count + (key == .up ? -1 : 1)) % matches.count
      return
    case .type(let character): query.append(character)
    case .backspace: _ = query.popLast()
    case .clear: query = ""
    default: return
    }
    // Match characters in order, so "lvt" finds "large-v3-turbo".
    let search = query.lowercased()
    if let number = Int(search), number > 0, number <= choices.count {
      matches = [choices[number - 1]]
      index = 0
      return
    }
    matches = choices.filter { model in
      var remaining = model.rawValue[...]
      for character in search {
        guard let i = remaining.firstIndex(of: character) else { return false }
        remaining = remaining[remaining.index(after: i)...]
      }
      return true
    }
    if search.isEmpty {
      index = matches.firstIndex { $0 == current } ?? 0
    } else {
      index = matches.firstIndex { $0.rawValue.hasPrefix(search) } ?? 0
    }
  }

  static var interactive: Bool {
    isatty(STDIN_FILENO) == 1 && isatty(STDERR_FILENO) == 1
      && ProcessInfo.processInfo.environment["TERM"] != "dumb"
  }

  private func detail(_ model: WhisperModel) -> String {
    if model == .silero { return " (voice detection only)" }
    return model == current ? " (current default)" : ""
  }

  mutating func choose(
    interactive: Bool, input: () -> String? = { readLine() }, output: (String) -> Void = writeError
  ) throws -> WhisperModel? {
    if interactive { return try run() }
    output(current == nil ? "Choose a model to install:" : "Choose the default Whisper model:")
    for (index, item) in choices.enumerated() {
      let marker = detail(item)
      output("  \(index + 1)  \(item.rawValue)  \(item.size)\(marker)")
    }
    while true {
      output("Enter a number or model name, or press Return to cancel:")
      guard let line = input() else { return nil }
      let value = line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      if value.isEmpty || value == "q" || value == "cancel" { return nil }
      if let number = Int(value), (1...choices.count).contains(number) {
        return choices[number - 1]
      }
      if let model = choices.first(where: { $0.rawValue == value }) { return model }
      output("Choose one of the listed models.")
    }
  }

  private mutating func run() throws -> WhisperModel? {
    var saved = termios()
    guard tcgetattr(STDIN_FILENO, &saved) == 0 else { throw posixError("read terminal settings") }
    var mode = saved
    // Handle Ctrl-C as input so that cancellation also restores terminal settings.
    mode.c_lflag &= ~tcflag_t(ICANON | ECHO | ISIG | IEXTEN)
    withUnsafeMutableBytes(of: &mode.c_cc) {
      $0[Int(VMIN)] = 1
      $0[Int(VTIME)] = 0
    }
    guard tcsetattr(STDIN_FILENO, TCSANOW, &mode) == 0 else {
      throw posixError("enable model picker")
    }
    defer {
      tcsetattr(STDIN_FILENO, TCSANOW, &saved)
      draw("\r\u{1B}[J")
    }
    while true {
      render()
      switch try readKey() {
      case .accept:
        if let selected { return selected }
      case .cancel: return nil
      case let key: move(key)
      }
    }
  }

  private func draw(_ text: String) {
    FileHandle.standardError.write(Data(text.utf8))
  }

  private func render() {
    var size = winsize()
    _ = ioctl(STDERR_FILENO, TIOCGWINSZ, &size)
    let width = size.ws_col > 1 ? Int(size.ws_col) - 1 : 79
    let prompt = current == nil ? "Install > " : "Model > "
    let search = prompt + query.suffix(max(0, width - prompt.count))
    var rows = [String(search)]
    for model in matches {
      let marker = model == selected ? "> " : "  "
      let label = model.rawValue.padding(toLength: 16, withPad: " ", startingAt: 0)
      rows.append(marker + label + model.size + detail(model))
    }
    if matches.isEmpty { rows.append("  No match") }
    rows.append("Up/Down move   Enter select   Esc cancel")
    let lines = rows.enumerated().map { i, row in
      let text = String(row.prefix(width))
      return i == index + 1 && selected != nil ? "\u{1B}[7m" + text + "\u{1B}[0m" : text
    }
    draw(
      "\r\u{1B}[J" + lines.joined(separator: "\r\n")
        + "\r\u{1B}[\(lines.count - 1)A\u{1B}[\(min(width, search.count))C")
  }

  private func byte() throws -> UInt8 {
    var value: UInt8 = 0
    let count = Darwin.read(STDIN_FILENO, &value, 1)
    guard count >= 0 else { throw posixError("read model selection") }
    return count == 0 ? 4 : value
  }

  private func readKey() throws -> Key {
    switch try byte() {
    case 3, 4: return .cancel
    case 10, 13: return .accept
    case 8, 127: return .backspace
    case 21: return .clear
    case 16: return .up
    case 14: return .down
    case 27:
      // Escape alone cancels. Arrow keys start with Escape followed by [ or O.
      var input = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
      guard poll(&input, 1, 80) > 0, [91, 79].contains(try byte()) else { return .cancel }
      while poll(&input, 1, 80) > 0 {
        switch try byte() {
        case 65: return .up
        case 66: return .down
        case 48...63: continue
        default: return .ignore
        }
      }
      return .ignore
    case let value where (32...126).contains(value): return .type(Character(UnicodeScalar(value)))
    default: return .ignore
    }
  }
}
