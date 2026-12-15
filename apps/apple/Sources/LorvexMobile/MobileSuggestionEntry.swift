import LorvexCore
import SwiftUI

struct MobileSuggestionEntry: View {
  let store: MobileStore
  private var cards: [TaskSuggestion] { store.reviewCards }
  @Binding var selection: TaskSuggestion?

  var body: some View {
    if let first = cards.first {
      Section {
        Button { selection = first } label: {
          HStack(spacing: LorvexDesign.Spacing.m) {
            Image(systemName: "sparkles").foregroundStyle(.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
              HStack {
                Text(MobileSuggestionCopy.label)
                if cards.count > 1 { Text(cards.count, format: .number).monospacedDigit() }
              }
              .font(.subheadline).foregroundStyle(.secondary)
              Text(verbatim: first.title).font(.headline).lineLimit(2)
              #if DEBUG
                if let status = store.deliveryLabel(first) {
                  Text(status).font(.subheadline).foregroundStyle(.secondary)
                }
              #endif
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
              .foregroundStyle(.tertiary).accessibilityHidden(true)
          }
          .padding(.vertical, LorvexDesign.Spacing.s)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("suggestions.open")
      }
    }
  }
}

extension View {
  /// Present from the page, so removing a card while it is being edited
  /// does not also tear down the editor.
  func suggestionReview(store: MobileStore, selection: Binding<TaskSuggestion?>) -> some View {
    modifier(MobileSuggestionSheet(store: store, selection: selection))
  }
}

/// Keep this outside the sheet. The banner's timeout and VoiceOver focus
/// must start after dismissal, including a swipe down between decisions.
private struct MobileSuggestionSheet: ViewModifier {
  let store: MobileStore
  @Binding var selection: TaskSuggestion?
  @State private var session = MobileSuggestionSession()

  func body(content: Content) -> some View {
    content.sheet(item: $selection, onDismiss: { session.finish(in: store) }) { card in
      MobileSuggestionReview(store: store, card: card, session: $session)
        #if os(iOS)
          .presentationSizing(.page)
        #endif
    }
  }
}

struct MobileSuggestionSession {
  private var added: [LorvexTask] = []
  private(set) var receipt: MobileCaptureReceipt?
  var openOnDismiss = false

  mutating func record(_ task: LorvexTask, lists: [LorvexList]) {
    guard !added.contains(where: { $0.id == task.id }) else { return }
    added.append(task)
    receipt = MobileCaptureReceipt(tasks: added, lists: lists)
  }

  @MainActor mutating func finish(in store: MobileStore) {
    defer { self = Self() }
    guard let receipt, !store.isDataImportRunning else { return }
    store.captureReceipt = receipt
    if openOnDismiss { store.openCaptureReceipt(receipt) }
  }
}
