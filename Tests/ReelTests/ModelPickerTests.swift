import Testing

@testable import Reel

struct ModelPickerTests {
  @Test func highlightsDefaultAndWraps() {
    var picker = ModelPicker(choices: [.base, .turbo], current: .turbo)
    #expect(picker.selected == .turbo)
    picker.move(.down)
    #expect(picker.selected == .base)
    picker.move(.up)
    #expect(picker.selected == .turbo)
    picker.move(.type("b"))
    #expect(picker.selected == .base)
  }

  @Test func filtersBySubsequenceAndRecoversFromNoMatches() {
    var picker = ModelPicker(choices: [.base, .turbo], current: .base)
    for letter in "LvT" { picker.move(.type(letter)) }
    #expect(picker.matches == [.turbo])
    picker.move(.type("x"))
    picker.move(.up)
    #expect(picker.selected == nil)
    picker.move(.backspace)
    #expect(picker.selected == .turbo)
    picker.move(.clear)
    #expect(picker.query.isEmpty)
    #expect(picker.selected == .base)
    picker.move(.type("2"))
    #expect(picker.selected == .turbo)
  }

  @Test func handlesOneInstalledModel() {
    var picker = ModelPicker(choices: [.turbo], current: .base)
    picker.move(.up)
    picker.move(.backspace)
    #expect(picker.selected == .turbo)
  }
}
