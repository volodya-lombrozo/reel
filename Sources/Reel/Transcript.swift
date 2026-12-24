import Foundation

struct Word: Codable {
  let text: String
  let start: Double
  let duration: Double
  let confidence: Double
}

struct Candidate {
  let language: String
  let words: [Word]

  var confidence: Double {
    guard !words.isEmpty else { return 0 }
    return words.map(\.confidence).reduce(0, +) / Double(words.count)
  }
}

struct Dialogue: Encodable {
  let start: Double
  let end: Double
  let language: String
  let text: String
  let confidence: Double?

  enum CodingKeys: String, CodingKey { case start, end, language, text, confidence, speaker }
  func encode(to encoder: Encoder) throws {
    var values = encoder.container(keyedBy: CodingKeys.self)
    try values.encode(start, forKey: .start)
    try values.encode(end, forKey: .end)
    try values.encode(language, forKey: .language)
    try values.encode(text, forKey: .text)
    try values.encode(confidence, forKey: .confidence)
    try values.encodeNil(forKey: .speaker)
  }
}

struct Transcript: Encodable {
  let source: String
  let duration: Double
  let dialogue: [Dialogue]
  let speakerIdentification = "unavailable"
  var segmentation = "pauses and processing boundaries; not verified speaker turns"
  var languageSelection = "highest mean recognition confidence per chunk; heuristic"
}

func dialogue(from candidate: Candidate, offset: Double) -> [Dialogue] {
  var groups: [[Word]] = []
  for word in candidate.words {
    if let previous = groups.last?.last,
      word.start - (previous.start + previous.duration) < 0.8
    {
      groups[groups.count - 1].append(word)
    } else {
      groups.append([word])
    }
  }
  return groups.map { words in
    Dialogue(
      start: offset + words.first!.start,
      end: offset + words.last!.start + words.last!.duration,
      language: candidate.language,
      text: words.map(\.text).joined(separator: " "),
      confidence: words.map(\.confidence).reduce(0, +) / Double(words.count))
  }
}

func timestamp(_ seconds: Double) -> String {
  let whole = Int(seconds)
  return String(format: "%02d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60)
}

func render(_ transcript: Transcript, json: Bool) throws -> String {
  if json {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try encoder.encode(transcript), as: UTF8.self)
  }
  return transcript.dialogue.map {
    "- [\(timestamp($0.start))-\(timestamp($0.end))] Speaker unknown (\($0.language)): \($0.text)"
  }.joined(separator: "\n")
}
