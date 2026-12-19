import Foundation
import Testing

extension StringProtocol {
  /// For wiring checks across platform boundaries. Only fold layout around calls,
  /// wrapped arguments and range operators. Keep identifiers and their order intact.
  var foldingSwiftLineBreaks: String {
    String(self)
      .replacingOccurrences(of: #"\(\n[ \t]*"#, with: "(", options: .regularExpression)
      .replacingOccurrences(of: #"\n[ \t]*\)"#, with: ")", options: .regularExpression)
      .replacingOccurrences(of: #"\n[ \t]*"#, with: " ", options: .regularExpression)
      .replacingOccurrences(of: " ... ", with: "...")
  }

  func containsSwiftFragment(_ fragment: String) -> Bool {
    foldingSwiftLineBreaks.contains(fragment.foldingSwiftLineBreaks)
  }
}

@Test
func swiftSourceFragmentsPreserveArgumentsAcrossLineWraps() {
  let source = """
    Menu(
      store: store,
      range: a...b
    )
    """
  #expect(source.containsSwiftFragment("Menu(store: store, range: a ... b)"))
  #expect(!source.containsSwiftFragment("Menu(store: other, range: a ... b)"))
  #expect(!source.containsSwiftFragment("Menu(range: a ... b, store: store)"))
  #expect(!source.containsSwiftFragment("Menu(store: store, range: a..<b)"))
}
