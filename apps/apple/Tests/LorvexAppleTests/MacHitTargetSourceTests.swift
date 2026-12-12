import Foundation
import Testing

private func macViewSource(_ name: String) throws -> String {
  let url = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appending(path: "Sources/LorvexApple/Views/\(name)")
  return try String(contentsOf: url, encoding: .utf8)
}

/// How many times `pattern` matches in `text`.
private func matchCount(_ pattern: String, in text: String) throws -> Int {
  try NSRegularExpression(pattern: pattern)
    .numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
}

@Test(
  "A small icon button on a Mac row is clickable over its whole frame, not only over its glyph",
  arguments: [
    ("MemoryEntryRow.swift", 16),
    ("HabitMomentumCard.swift", 24),
  ])
func smallIconButtonFramesCarryAContentShape(file: String, side: Int) throws {
  let text = try macViewSource(file)
  let framed = #"\.frame\(width: \#(side), height: \#(side)\)"#
  // A decorative background inside the button label must not shrink the
  // rectangular hit target to the glyph or to the background circle.
  let shaped = framed + #"\s*(?:\.background\([^\n]+\)\s*)?\.contentShape\(Rectangle\(\)\)"#

  #expect(try matchCount(framed, in: text) == 2)
  #expect(try matchCount(shaped, in: text) == 2)
}

@Test("The Lists catalog card opens its list from its padding, not only from its text")
func listCatalogCardTapIncludesItsPadding() throws {
  let text = try macViewSource("ListCatalogRow.swift")

  #expect(text.contains("openList\n      rowContent\n        .padding(.horizontal"))
  #expect(text.contains(".fill(rowBackground)\n      .contentShape(Rectangle())\n      .onTapGesture(perform: select)"))
}
