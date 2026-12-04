import Foundation
import LorvexCore
import Testing

@Suite("Compact clock times in multilingual Quick Add")
struct CaptureHourClockOverlapTests {
  private func parse(_ line: String, _ languages: [String]) -> LorvexCaptureParse {
    LorvexCaptureParser.parse(line, lists: [], today: "2026-12-03", languages: languages)
  }

  @Test(arguments: [["pl", "de"], ["de", "pl"], ["es", "de"], ["de", "es"]])
  func clockAndDurationKeepTheirOwnFields(languages: [String]) {
    for (line, minute, length) in [
      ("Meeting 15h", 900, nil as Int?),
      ("Meeting um 3h", 900, nil),
      ("Meeting um 15h20", 920, nil),
      ("Meeting um 15h 20 min", 900, 20),
      ("Meeting um 15h #work 20 min", 900, 20),
      ("Meeting 20 min um 15h", 900, 20),
    ] {
      let parsed = parse(line, languages)
      #expect(parsed.title == "Meeting", "\(line), \(languages)")
      #expect(parsed.startMinutes == minute, "\(line), \(languages)")
      #expect(parsed.estimatedMinutes == length, "\(line), \(languages)")
    }
  }

  @Test func addingADurationLanguageKeepsTheOriginalClockPhrase() {
    for (language, clock) in [("de", "um 15h"), ("fr", "à 15h"), ("pt", "às 15h"), ("vi", "lúc 15h")] {
      let line = "Meeting " + clock
      let baseline = parse(line, [language])
      #expect(baseline.startMinutes == 900)
      for other in ["es", "pl"] {
        for languages in [[other, language], [language, other]] {
          #expect(parse(line, languages) == baseline, "\(clock), \(languages)")
          let pasted = line.decomposedStringWithCanonicalMapping
          #expect(parse(pasted, languages) == parse(pasted, [language]))
        }
      }
    }
  }

  @Test func aClockBesideAWeeklyCadenceLeavesBothIntact() {
    let parsed = parse("Inglês às terças às 19h", ["pl", "pt"])
    #expect(parsed.title == "Inglês")
    #expect(parsed.recurrence?.byDay == ["TU"])
    #expect(parsed.startMinutes == 1140 && parsed.estimatedMinutes == nil)
    // A clock with no task name falls back to the whole input as its title.
    #expect(parse("à 15h", ["es", "fr"]) == LorvexCaptureParser.plainTitle("à 15h"))
  }

  @Test func explicitLengthsAndSingleLanguageHoursKeepTheirMeaning() {
    for (line, languages) in [
      ("Meeting przez 15h", ["pl", "de"]), ("Meeting für 15h", ["pl", "de"]),
      ("Meeting durante 15h", ["es", "de"]), ("Meeting 15h", ["pl"]),
      ("Meeting 15h", ["en"]), ("Meeting 24h", ["pl", "de"]),
    ] {
      let parsed = parse(line, languages)
      #expect(parsed.title == "Meeting", "\(line)")
      #expect(parsed.startMinutes == nil)
      #expect(parsed.estimatedMinutes == (line.hasSuffix("24h") ? 1440 : 900))
    }
  }
}
