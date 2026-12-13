import SwiftUI

/// Membership in a draft, never a task completion. Keep each row in place so
/// the next click can restore it without losing other changes to the draft.
struct SuggestionSteps: Equatable {
  let original: [String]
  private(set) var included: IndexSet

  init(original: [String], retained: [String]) {
    self.original = original
    included = []
    var next = 0
    for index in original.indices where next < retained.count && original[index] == retained[next] {
      included.insert(index)
      next += 1
    }
  }

  var values: [String] { included.map { original[$0] } }

  mutating func toggle(_ index: Int) {
    if included.contains(index) { included.remove(index) } else { included.insert(index) }
  }
}

public struct SuggestionChecklistRows: View {
  private let original: [String]
  @Binding private var retained: [String]
  private let remove: String
  private let restore: String
  @State private var selection: SuggestionSteps?

  public init(original: [String], retained: Binding<[String]>, remove: String, restore: String) {
    self.original = original
    _retained = retained
    self.remove = remove
    self.restore = restore
  }

  // Equal titles can occur more than once. Remember which occurrence was
  // removed while editing, but derive fresh positions after a revision.
  private var steps: SuggestionSteps {
    if let selection, selection.original == original, selection.values == retained { return selection }
    return SuggestionSteps(original: original, retained: retained)
  }

  public var body: some View {
    let current = steps
    ForEach(original.indices, id: \.self) { index in
      let included = current.included.contains(index)
      let label = included ? remove : restore
      HStack(spacing: LorvexDesign.Spacing.s) {
        Text(index + 1, format: .number)
          .monospacedDigit()
          .font(LorvexDesign.Typography.tertiaryText)
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
        Text(verbatim: original[index])
          .strikethrough(!included)
          .foregroundStyle(included ? Color.primary : .secondary)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
        Button {
          var updated = steps
          updated.toggle(index)
          selection = updated
          retained = updated.values
        } label: {
          Image(systemName: included ? "minus.circle" : "arrow.uturn.backward.circle")
            .foregroundStyle(included ? Color.secondary : LorvexDesign.Palette.accent)
            #if os(macOS)
              .frame(width: 28, height: 28)
            #else
              .frame(width: 44, height: 44)
            #endif
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(label)
        .accessibilityLabel(Text(verbatim: label + " " + original[index]))
        .accessibilityIdentifier("suggestions.step.\(index)")
      }
    }
  }
}
