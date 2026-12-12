import Foundation
import Testing

private func source(_ path: String) throws -> String {
  let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
  return try String(contentsOf: root.appending(path: path), encoding: .utf8)
}

@Test("The schedule reserves separate space for dismissing and applying a suggestion")
func suggestionAnswersKeepTheirOwnSpace() throws {
  let sheet = try source("Sources/LorvexMobile/MobileTodayScheduleSheet.swift")
  // Dismiss lives in the phone's bar or the tablet's pane header. The
  // bottom action alone has the full readable width. TodayScheduleButtonTests
  // exercises the rendered controls while scrolling at large text sizes.
  #expect(sheet.contains(".mobileEditorSheetPresentation(opensFullHeight: store.proposedDayTimes != nil)"))
  #expect(sheet.contains("ToolbarItem(placement: .cancellationAction)"))
  #expect(sheet.components(separatedBy: "MobileDismissSuggestion(store: store)").count == 3)
  let start = try #require(sheet.range(of: ".safeAreaInset(edge: .bottom"))
  let end = try #require(sheet[start.upperBound...].range(of: ".reduceMotionAnimation("))
  let inset = sheet[start.lowerBound..<end.lowerBound]
  #expect(inset.contains("!proposal.placements.isEmpty"))
  #expect(inset.contains("store.useSuggestedDayTimes()"))
  #expect(inset.contains(".fixedSize(horizontal: false, vertical: true)"))
  #expect(inset.contains(".frame(maxWidth: .infinity, minHeight: 44)"))
  #expect(!inset.contains("MobileDismissSuggestion"))
}
