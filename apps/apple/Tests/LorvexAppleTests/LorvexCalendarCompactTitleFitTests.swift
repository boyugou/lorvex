import Testing

@testable import LorvexCore

@Suite("Compact block title fit")
struct LorvexCalendarCompactTitleFitTests {
  @Test("Short words keep the full size")
  func shortWordsKeepSize() {
    #expect(LorvexCalendarCompactTitleFit.scale(title: "1:1 with Sam", size: 11, width: 40) == 1)
  }

  @Test("A word wider than the block shrinks the face to fit it")
  func longWordShrinks() {
    let scale = LorvexCalendarCompactTitleFit.scale(title: "Roadmap sync", size: 11, width: 30)
    #expect(scale < 1)
    #expect(scale >= LorvexCalendarCompactTitleFit.minimumScale)
  }

  @Test("The face never shrinks below the floor, and an unmeasured block keeps it whole")
  func floorAndUnmeasured() {
    #expect(
      LorvexCalendarCompactTitleFit.scale(title: "Internationalization", size: 11, width: 10)
        == LorvexCalendarCompactTitleFit.minimumScale)
    #expect(LorvexCalendarCompactTitleFit.scale(title: "Roadmap", size: 11, width: 0) == 1)
  }

  @Test("Short titles remain visible at large text sizes in a phone week")
  func shortTitleUsesItsGlyphWidth() {
    let fit = LorvexCalendarCompactTitleFit.presentation(title: "Sleep", size: 17, width: 34)
    #expect(fit.text == "Sleep")
    let lunch = LorvexCalendarCompactTitleFit.presentation(title: "Lunch with Sam", size: 17, width: 36)
    #expect(lunch.text == "Lunch with Sam")
  }

  @Test("A word too wide at the floor leaves room for subsequent words")
  func overlongWordDoesNotTruncateTheWholeTitle() throws {
    let fit = LorvexCalendarCompactTitleFit.presentation(
      title: "Internationalization sync", size: 11, width: 33)
    let title = try #require(fit.text)
    #expect(title.contains("… sync"))
    #expect(fit.lineLimit > 1)
  }

  @Test("A title can use the next line after a hyphen without losing the second word")
  func hyphenatedTitleKeepsItsEnding() {
    for title in ["Design-Review", "Design‐Review", "  Re-check  follow-up  "] {
      let fit = LorvexCalendarCompactTitleFit.presentation(title: title, size: 11, width: 39)
      #expect(fit.text == title)
    }
    let words = LorvexCalendarCompactTitleFit.words(in: "Check-in 2027-01-05 A‑B").map(\.text)
    #expect(words == ["Check-", "in", "2027-01-05", "A‑B"])
  }

  @Test("Chinese text keeps its natural wrapping and original size")
  func chineseKeepsItsSize() {
    let title = "季度规划研讨会议安排"
    let fit = LorvexCalendarCompactTitleFit.presentation(title: title, size: 11, width: 30)
    #expect(fit.text == title)
    #expect(fit.size == 11)
    #expect(fit.lineLimit > 1)
  }

  @Test("A Thai title is cut into dictionary words, not at its characters")
  func thaiTitleBreaksBetweenWords() {
    let title = "การประชุมวางแผนรายไตรมาส"
    let words = LorvexCalendarCompactTitleFit.words(in: title).map(\.text)
    #expect(words.count > 1)
    #expect(words.joined() == title)
    #expect(words.allSatisfy { !$0.isEmpty })
    #expect(LorvexCalendarCompactTitleFit.words(in: title).allSatisfy { !$0.wrapsBetweenCharacters })
  }

  @Test("A Thai word wider than the block keeps the title on one line instead of splitting it")
  func thaiWordTooWideTakesOneLine() {
    let title = "การประชุมวางแผนรายไตรมาส"
    #expect(LorvexCalendarCompactTitleFit.presentation(title: title, size: 11, width: 30).lineLimit == 1)
    #expect(LorvexCalendarCompactTitleFit.presentation(title: title, size: 11, width: 120).lineLimit > 1)
    // The face shrinks for the longest word, within the floor.
    let scale = LorvexCalendarCompactTitleFit.scale(title: title, size: 11, width: 40)
    #expect(scale < 1)
    #expect(scale >= LorvexCalendarCompactTitleFit.minimumScale)
  }

  @Test("Words keep Latin runs whole and cut only the Thai run beside them")
  func mixedTitlesCutOnlyTheUnspacedRun() {
    let words = LorvexCalendarCompactTitleFit.words(in: "Zoom ประชุมทีม Roadmap").map(\.text)
    #expect(words.first == "Zoom")
    #expect(words.last == "Roadmap")
    #expect(words.count >= 4)
  }

  @Test("Extremely narrow overlaps show the marker when no useful text fits")
  func narrowLaneDrawsNoTitle() {
    #expect(LorvexCalendarCompactTitleFit.presentation(title: "Workshop", size: 11, width: 8).text == nil)
    #expect(LorvexCalendarCompactTitleFit.presentation(title: "Workshop", size: 11, width: 0).text == nil)
    #expect(LorvexCalendarCompactTitleFit.presentation(title: "Workshop", size: 11, width: 40).text != nil)
  }
}
