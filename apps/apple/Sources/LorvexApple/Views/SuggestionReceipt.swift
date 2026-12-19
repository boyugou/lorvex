import LorvexCore
import SwiftUI

struct SuggestedTaskLink: Identifiable {
  let id: LorvexTask.ID
  let title: String
  let listID: LorvexList.ID?
}

/// A window-local history of tasks actually created in this pass. A decline,
/// a deadline change or a duplicate comparison must never announce a new task.
@MainActor @Observable
final class SuggestionReviewSession {
  static let sheetWidth: CGFloat = 540
  static var gutter: CGFloat {
    NSScroller.preferredScrollerStyle == .legacy
      ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
  }

  var presented = false
  var openOnDismiss: LorvexTask.ID?
  private(set) var added: [SuggestedTaskLink] = []

  func begin() {
    clear()
    presented = true
  }

  func record(_ task: LorvexTask) {
    added.insert(SuggestedTaskLink(id: task.id, title: task.title, listID: task.listID), at: 0)
  }

  func clear() {
    added.removeAll()
    openOnDismiss = nil
  }
}

extension View {
  func suggestionSheetSize() -> some View {
    frame(width: SuggestionReviewSession.sheetWidth)
      .frame(maxHeight: 520)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// Keep the most recent result one click away. Earlier decisions are still
/// reachable without pushing the remaining offers below the fold.
struct SuggestionReceipt: View {
  let tasks: [SuggestedTaskLink]
  let lists: [LorvexList]
  let open: (LorvexTask.ID) -> Void
  var close: (() -> Void)?

  private var openLabel: String {
    String(
      localized: "calendar.task.open", defaultValue: "Open Task",
      table: "Localizable", bundle: LorvexL10n.bundle)
  }

  private func destination(_ task: SuggestedTaskLink) -> String? {
    lists.first { $0.id == task.listID }?.displayName
  }

  var body: some View {
    if let task = tasks.first {
      let list = destination(task)
      let summary = [task.title, list].compactMap { $0 }.joined(separator: " · ")
      HStack(spacing: LorvexDesign.Spacing.s) {
        Button {
          open(task.id)
        } label: {
          HStack(spacing: LorvexDesign.Spacing.s) {
            Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(LorvexDesign.Palette.done)
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
              Text(userContent: task.title).font(LorvexDesign.Typography.primaryEmphasis)
                .foregroundStyle(Color.primary)
              if let list {
                Text(userContent: list).foregroundStyle(LorvexDesign.Palette.taskMetadata).truncationMode(.middle)
              }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if close == nil {
              Text(openLabel).lineLimit(1).foregroundStyle(LorvexDesign.Palette.accent)
            } else {
              Image(systemName: "chevron.forward").foregroundStyle(Color.secondary)
            }
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(WorkspaceToolbarButtonStyle())
        .help(Text(verbatim: summary))
        .accessibilityLabel(Text(verbatim: openLabel + " · " + summary))
        .accessibilityIdentifier("today.suggestions.open")
        if tasks.count > 1 {
          Menu {
            ForEach(tasks) { saved in
              Button {
                open(saved.id)
              } label: {
                Text(userContent: [saved.title, destination(saved)].compactMap { $0 }.joined(separator: " · "))
              }
            }
          } label: {
            Label(tasks.count.formatted(), systemImage: "list.bullet")
          }
          .menuStyle(.borderlessButton)
          .fixedSize()
          .accessibilityLabel(openLabel)
          .accessibilityValue(Text(tasks.count, format: .number))
        }
        if let close {
          Button(action: close) { Image(systemName: "xmark") }
            .buttonStyle(WorkspaceToolbarButtonStyle())
            .accessibilityLabel(
              String(
                localized: "common.close", defaultValue: "Close",
                table: "Localizable", bundle: LorvexL10n.bundle))
        }
      }
      .font(LorvexDesign.Typography.secondaryText)
    }
  }
}
