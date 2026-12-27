import LorvexCore
import SwiftUI

/// Today already marks the briefing with a sparkle. Tasks supplies its own.
struct MobileSuggestionLink: View {
  let store: MobileStore
  @Binding var selection: TaskSuggestion?
  var showsMarker = false

  var body: some View {
    let cards = store.reviewCards
    if let first = cards.first {
      Button {
        selection = first
      } label: {
        HStack(spacing: LorvexDesign.Spacing.m) {
          if showsMarker {
            Image(systemName: "sparkles").foregroundStyle(.tint).accessibilityHidden(true)
          }
          LorvexSuggestionPreview(
            label: MobileSuggestionCopy.label, count: cards.count,
            first: first, deadlineLabel: MobileSuggestionCopy.apply)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("suggestions.open")
      #if DEBUG
        if let status = store.deliveryLabel(first) {
          Text(status).font(.subheadline).foregroundStyle(.secondary)
        }
      #endif
    }
  }
}

struct MobileSuggestionEntry: View {
  let store: MobileStore
  @Binding var selection: TaskSuggestion?

  var body: some View {
    if !store.reviewCards.isEmpty {
      Section {
        MobileSuggestionLink(store: store, selection: $selection, showsMarker: true)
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
