import Foundation
import Testing

private func source(_ path: String) throws -> String {
  let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
  return try String(contentsOf: root.appending(path: path), encoding: .utf8)
}

@Test("Dates in the check-in row and the period history use at least secondary contrast")
func mobileHabitDatesAreAtLeastSecondary() throws {
  for file in ["MobileHabitDaysStrip", "MobileHabitRhythmPanel"] {
    let section = try source("Sources/LorvexMobile/\(file).swift")
    #expect(!section.contains("AnyShapeStyle(.tertiary)"))
    #expect(!section.contains(".foregroundStyle(.tertiary)"))
  }
}
