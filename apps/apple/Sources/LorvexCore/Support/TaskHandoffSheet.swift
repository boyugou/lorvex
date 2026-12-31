#if os(macOS) || os(iOS)
  import SwiftUI

  /// The task being reviewed stays fixed while the selection or the synced
  /// copy changes. Dismiss at commit, before publishing to other devices.
  public struct TaskHandoffSheet: View {
    public typealias Save = @MainActor (String?, @MainActor () -> Void) async -> Bool

    private let task: LorvexTask
    private let action: String
    private let reference: HandoffReference?
    private let requestLabel: String
    private let contextLabel: String
    private let save: Save
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @FocusState private var focused: Bool
    @State private var draft = ""
    @State private var saving = false
    @State private var failed = false

    public init(
      task: LorvexTask, action: String, requestLabel: String, contextLabel: String, save: @escaping Save
    ) {
      reference = HandoffReference(task)
      self.requestLabel = requestLabel
      self.contextLabel = contextLabel
      self.task = task
      self.action = action
      self.save = save
    }

    private var tooLong: Bool {
      do {
        _ = try SwiftLorvexCoreService.preparedDelegationRequest(draft)
        return false
      } catch { return true }
    }

    public var body: some View {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
        #if os(iOS)
          LorvexScrollView { editor.padding(.top, LorvexDesign.Spacing.s) }
            .scrollBounceBehavior(.basedOnSize)
        #else
          editor
        #endif
        ViewThatFits(in: .horizontal) {
          HStack(spacing: LorvexDesign.Spacing.m) {
            Spacer(minLength: 0)
            cancel.fixedSize()
            confirm.fixedSize()
          }
          VStack(spacing: LorvexDesign.Spacing.s) {
            confirm
            cancel
          }
          .frame(maxWidth: .infinity)
        }
      }
      .padding(LorvexDesign.Spacing.l)
      .disabled(saving)
      .interactiveDismissDisabled(saving || !draft.isEmpty)
      .onAppear { focused = true }
      #if os(macOS)
        .frame(width: 480)
      #endif
    }

    private var editor: some View {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
        Text(userContent: task.title)
          .font(LorvexDesign.Typography.detailTitle)
          .lineLimit(3)
          .accessibilityAddTraits(.isHeader)
        TextField(
          String(localized: "handoff.instructions", defaultValue: "Instructions (optional)", bundle: CoreL10n.bundle),
          text: $draft, axis: .vertical
        )
        .textFieldStyle(.plain)
        .lineLimit((textSize.isAccessibilitySize ? 1 : 3)...6)
        .focused($focused)
        .padding(LorvexDesign.Spacing.m)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: LorvexDesign.Radius.m))
        .accessibilityIdentifier("handoff.instructions")
        .onChange(of: draft) { failed = false }
        if tooLong || failed {
          Label(
            tooLong
              ? String(
                localized: "error.reason.text_too_long",
                defaultValue: "This text is too long. Shorten it and try again.", bundle: CoreL10n.bundle)
              : String(
                localized: "handoff.failed",
                defaultValue: "Couldn’t hand over this task. Reopen it to check for changes.",
                bundle: CoreL10n.bundle),
            systemImage: "exclamationmark.circle"
          ).font(LorvexDesign.Typography.secondaryText)
        }
        if let reference {
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
            if let request = reference.request {
              HandoffExcerpt(title: requestLabel, text: request, identifier: "handoff.request")
            }
            if let notes = reference.notes {
              HandoffExcerpt(title: contextLabel, text: notes, identifier: "handoff.context")
            }
          }
        }
        Text(
          String(
            localized: "handoff.delivery",
            defaultValue: "Your assistant can see this task the next time it checks Lorvex.", bundle: CoreL10n.bundle)
        )
        .font(LorvexDesign.Typography.secondaryText)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var cancel: some View {
      Button(String(localized: "common.cancel", defaultValue: "Cancel", bundle: CoreL10n.bundle)) {
        dismiss()
      }
      .keyboardShortcut(.cancelAction)
      .accessibilityIdentifier("handoff.cancel")
      #if os(iOS)
        .controlSize(.large)
        .buttonStyle(.bordered)
      #endif
    }

    private var confirm: some View {
      Button {
        guard !saving, !tooLong else { return }
        saving = true
        Task {
          let saved = await save(draft) { dismiss() }
          if !saved {
            failed = true
            saving = false
          }
        }
      } label: {
        Text(action).fixedSize(horizontal: false, vertical: true)
      }
      .disabled(tooLong)
      .accessibilityIdentifier("handoff.confirm")
      #if os(macOS)
        .keyboardShortcut(.defaultAction)
      #else
        .controlSize(.large)
        .buttonStyle(.borderedProminent)
      #endif
    }
  }

  private struct HandoffExcerpt: View {
    let title: String
    let text: String
    let identifier: String
    @State private var expanded = false

    var body: some View {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
        Button {
          lorvexAnimated(LorvexDesign.Motion.quick) { expanded.toggle() }
        } label: {
          VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
            HStack(spacing: LorvexDesign.Spacing.xs) {
              Text(title).fontWeight(.semibold)
              LorvexDisclosureChevron(isExpanded: expanded).imageScale(.small)
            }
            .foregroundStyle(.secondary)
            if !expanded {
              Text(userContent: text).lineLimit(1).accessibilityHidden(true)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          #if os(iOS)
            // With the keyboard up, iOS can inset and scale the whole
            // sheet. A 44 pt row measured 42.25 pt on a 402 pt phone.
            .frame(minHeight: 48, alignment: .leading)
          #endif
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .lorvexFoldState(isExpanded: expanded)
        .accessibilityIdentifier(identifier)
        if expanded {
          #if os(macOS)
            ViewThatFits(in: .vertical) {
              fullText
              LorvexScrollView { fullText }
            }
            .frame(maxHeight: 124)
          #else
            fullText
          #endif
        }
      }
      .font(LorvexDesign.Typography.secondaryText)
    }

    private var fullText: some View {
      Text(userContent: text)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .accessibilityIdentifier(identifier + ".text")
    }
  }
#endif
