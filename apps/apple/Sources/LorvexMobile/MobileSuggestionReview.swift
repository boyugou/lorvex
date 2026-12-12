import LorvexCore
import SwiftUI

struct MobileSuggestionReview: View {
  private typealias Copy = MobileSuggestionCopy
  private enum Leave { case close, switchTo(TaskSuggestion), decline }
  let store: MobileStore
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var size
  @State private var selected: TaskSuggestion
  @State private var draft: TaskProposal?
  @State private var comparison: TaskSuggestionMatch?
  @State private var busy = false
  @State private var leave: Leave?
  @State private var failure: String?

  init(store: MobileStore, card: TaskSuggestion) {
    self.store = store
    _selected = State(initialValue: card)
    _draft = State(initialValue: card.proposal)
    _comparison = State(initialValue: card.match)
  }

  private var cards: [TaskSuggestion] { store.snapshot.today.suggestions }
  private var latest: TaskSuggestion? { cards.first { $0.reviewID == selected.reviewID } }
  private var current: Bool { latest?.id == selected.id }
  private var edits: SuggestionDraftEdit? {
    guard let original = selected.proposal, let draft, original != draft else { return nil }
    return SuggestionDraftEdit(version: selected.id, original: original, value: draft)
  }

  var body: some View {
    NavigationStack {
      GeometryReader { proxy in
        let wide = proxy.size.width >= 740 && !size.isAccessibilitySize
        HStack(spacing: 0) {
          if wide {
            List(cards) { card in
              Button { request(.switchTo(card)) } label: {
                VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
                  Text(verbatim: card.title).font(.headline)
                  Text(verbatim: card.reason).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                .padding(.vertical, LorvexDesign.Spacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .listRowBackground(card.id == selected.id ? Color.accentColor.opacity(0.12) : Color.clear)
              .accessibilityAddTraits(card.id == selected.id ? .isSelected : [])
            }
            .listStyle(.plain)
            .mobileSystemContentMargins()
            .frame(width: min(340, proxy.size.width * 0.34))
            Divider()
          }
          editor
            .toolbar {
              if !wide && cards.count > 1 {
                ToolbarItem(placement: .primaryAction) {
                  Menu {
                    ForEach(cards) { card in
                      Button { request(.switchTo(card)) } label: {
                        if card.id == selected.id {
                          Label(card.title, systemImage: "checkmark")
                        } else {
                          Text(verbatim: card.title)
                        }
                      }
                    }
                  } label: {
                    HStack(spacing: LorvexDesign.Spacing.xs) {
                      Image(systemName: "list.bullet")
                      Text(cards.count, format: .number).monospacedDigit()
                    }
                    .accessibilityLabel(Copy.label)
                    .accessibilityValue(Text(cards.count, format: .number))
                  }
                }
              }
            }
        }
        .disabled(busy)
      }
      .mobileSheetTitle(Copy.label)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(Copy.done) { request(.close) }.disabled(busy)
        }
      }
    }
    .mobileSystemContentMargins()
    .lineLimit(nil)
    .interactiveDismissDisabled(busy || edits != nil)
    .confirmationDialog(Copy.edits, isPresented: Binding(get: { leave != nil }, set: { if !$0 { leave = nil } }),
      titleVisibility: .visible) {
      if let leave {
        Button(Copy.discard, role: .destructive) { perform(leave) }
        Button(Copy.cancel, role: .cancel) {}
      }
    }
  }

  private var editor: some View {
    ScrollViewReader { scroll in
      List {
        if !current && !busy {
          Section {
            if let latest {
              Label(Copy.updated, systemImage: "arrow.triangle.2.circlepath").foregroundStyle(.tint)
              Text(verbatim: latest.title).font(.headline)
              Text(verbatim: latest.reason)
              if let merged = edits?.recovery(for: latest) {
                Button(Copy.carry) { select(latest, recovered: merged.value) }
              }
              Button(Copy.latest) { select(latest) }
            } else {
              Text(Copy.stale)
            }
          }
          .id("revision")
        }
        if let displayed = draft {
          let revision = selected.id
          let binding = Binding(get: { selected.id == revision ? draft ?? displayed : displayed },
            set: { if selected.id == revision && current && !busy { draft = $0 } })
          MobileSuggestionFields(proposal: binding, card: selected, lists: store.lists?.lists ?? [],
            timeZone: store.logicalTimeZone)
            .disabled(!current)
        } else if case .deadline(let change) = selected.action {
          MobileSuggestionDeadline(card: selected, change: change, lists: store.lists?.lists ?? [])
        }
        if let comparison, current {
          MobileSuggestionComparison(match: comparison, lists: store.lists?.lists ?? [])
        }
        if let failure {
          Text(verbatim: failure).foregroundStyle(LorvexDesign.Palette.overdue).id("error")
        }
        if current {
          Section {
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
            layout {
              Button { request(.decline) } label: {
                Text(comparison == nil ? Copy.dismiss : Copy.keep)
                  .frame(minWidth: 88, maxWidth: draft == nil && !size.isAccessibilitySize ? nil : .infinity, minHeight: 44)
              }
              .buttonStyle(.borderless)
              .foregroundStyle(.secondary)
              .accessibilityIdentifier("suggestions.dismiss")
              Button { submit(decision) } label: {
                HStack {
                  if busy { ProgressView() }
                  Text(actionTitle).frame(maxWidth: .infinity)
                }
              }
              .buttonStyle(.borderedProminent)
              .controlSize(.large)
              .disabled(draft?.draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true)
              .accessibilityIdentifier("suggestions.accept")
            }
          }
          .listRowBackground(Color.clear)
          .listRowSeparator(.hidden)
        }
      }
      #if os(iOS)
        .listStyle(.insetGrouped)
      #endif
      .contentMargins(.top, LorvexDesign.Spacing.m, for: .scrollContent)
      .scrollDismissesKeyboard(.interactively)
      .id(selected.id)
      .onChange(of: latest?.id) { if !busy { scroll.scrollTo("revision", anchor: .top) } }
      .onChange(of: failure) { if failure != nil { scroll.scrollTo("error") } }
      .onChange(of: draft) { old, new in
        guard old != nil, new != nil else { return }
        failure = nil
        comparison = edits == nil ? selected.match : nil
      }
    }
  }

  private var actionTitle: String {
    if draft == nil { return Copy.apply }
    return comparison == nil ? Copy.add : Copy.separate
  }

  private var decision: TaskSuggestionDecision {
    if draft == nil { return .applyDeadline }
    if let comparison { return .addSeparately(edits?.value, confirming: comparison) }
    if let edits { return .edited(edits.value) }
    return .accept
  }

  private func request(_ action: Leave) {
    if case .switchTo(let card) = action, card.id == selected.id { return }
    if edits != nil { leave = action } else { perform(action) }
  }

  private func perform(_ action: Leave) {
    switch action {
    case .close: dismiss()
    case .switchTo(let card): select(card)
    case .decline: submit(.dismiss)
    }
  }

  private func select(_ card: TaskSuggestion, recovered: TaskProposal? = nil) {
    selected = card
    draft = recovered ?? card.proposal
    comparison = recovered == nil ? card.match : nil
    failure = nil
  }

  private func submit(_ decision: TaskSuggestionDecision) {
    guard current, !busy else { return }
    busy = true
    failure = nil
    Task {
      let outcome = await store.resolveLocalSuggestion(selected.id, decision: decision)
      busy = false
      switch outcome {
      case .resolved:
        if let next = cards.first { select(next) } else { dismiss() }
      case .stale: failure = Copy.stale
      case .compare(let match): comparison = match
      case .failed: failure = store.errorMessage
      }
    }
  }
}
