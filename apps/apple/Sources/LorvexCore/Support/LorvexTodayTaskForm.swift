#if os(iOS) || os(macOS)
  import SwiftUI

  extension LorvexDesign {
    /// A floating iPhone sheet draws a 44-point control at about 42 points.
    /// Keep the visible target at least 44 points on both first-run pages.
    public static let setupTarget: CGFloat = {
      #if os(iOS)
        48
      #else
        44
      #endif
    }()
  }

  /// Owned by the sheet, so changing pages never commits or clears the title.
  public struct LorvexWelcomeDraft {
    public var title = ""
    public private(set) var requestedSync = false

    public init() {}

    public enum AfterSyncRequest { case resumeDraft, finish }

    public mutating func didRequestSync() -> AfterSyncRequest {
      requestedSync = true
      return hasTask ? .resumeDraft : .finish
    }

    fileprivate var hasTask: Bool { title.trimmedNilIfEmpty != nil }
  }

  /// Welcome saves a literal title to Today. Hold the draft and keep the
  /// form disabled after submission until the host dismisses the sheet.
  public struct LorvexTodayTaskForm: View {
    public struct Welcome {
      let draft: Binding<LorvexWelcomeDraft>
      let discardTitle: String
      let discard: String
      let context: String
      let assistant: (title: String, open: () -> Void)?
      let sync: () -> Void
      let skip: () -> Void

      public init(
        draft: Binding<LorvexWelcomeDraft>, discardTitle: String, discard: String,
        context: String, assistant: (title: String, open: () -> Void)? = nil,
        sync: @escaping () -> Void, skip: @escaping () -> Void
      ) {
        self.draft = draft
        self.discardTitle = discardTitle
        self.discard = discard
        self.context = context
        self.assistant = assistant
        self.sync = sync
        self.skip = skip
      }
    }

    @Environment(\.dynamicTypeSize) private var type
    private let welcome: Welcome
    private let create: (String) async throws -> Void
    @FocusState private var titleFocused: Bool
    @State private var pendingExit: (() -> Void)?
    @State private var saving = false
    @State private var errorMessage: String?

    private var title: Binding<String> { welcome.draft.title }

    public init(welcome: Welcome, create: @escaping (String) async throws -> Void) {
      self.welcome = welcome
      self.create = create
    }

    public var body: some View {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          HStack {
            if !type.isAccessibilitySize { LorvexPageLabel(welcome.context) }
            Spacer()
            skipButton
          }
          Text(
            String(
              localized: "setup.first_task.question", defaultValue: "What would you like to do today?",
              bundle: CoreL10n.bundle), serifVoice: .pageSentence
          )
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
        }
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
          titleField
          if let errorMessage {
            Text(errorMessage)
              .font(LorvexDesign.Typography.secondaryText)
              .foregroundStyle(.secondary)
              .accessibilityIdentifier("today.firstTask.error")
          }
          #if os(macOS)
            submitButton
          #endif
        }
        #if os(macOS)
          Divider()
          ViewThatFits(in: .horizontal) {
            HStack(spacing: LorvexDesign.Spacing.l) { welcomeActions }
              .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 0) { welcomeActions }
          }
        #else
          ViewThatFits(in: .horizontal) {
            HStack(spacing: LorvexDesign.Spacing.m) {
              welcomeActions.fixedSize(horizontal: true, vertical: false)
              Spacer(minLength: 0)
              submitButton.fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: LorvexDesign.Spacing.s) {
              submitButton
              welcomeActions
            }
          }
        #endif
      }
      .disabled(saving)
      .alert(
        welcome.discardTitle,
        isPresented: Binding(
          get: { pendingExit != nil },
          set: { if !$0 { pendingExit = nil } }
        ), presenting: pendingExit
      ) { exit in
        Button(welcome.discard, role: .destructive, action: exit)
        Button(String(localized: "common.cancel", defaultValue: "Cancel", bundle: CoreL10n.bundle), role: .cancel) {}
      } message: { _ in
        Text(verbatim: title.wrappedValue)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titleField: some View {
      let label = String(localized: "capture.title.a11y", defaultValue: "Task title", bundle: CoreL10n.bundle)
      let shape = RoundedRectangle(cornerRadius: LorvexDesign.Radius.m, style: .continuous)
      return TextField(label, text: title, prompt: Text(label).foregroundColor(LorvexDesign.Palette.taskMetadata))
        .focused($titleFocused)
        #if os(macOS)
          .task { titleFocused = true }
        #endif
        .textFieldStyle(.plain)
        .font(LorvexDesign.Typography.primaryText)
        .padding(.horizontal, LorvexDesign.Spacing.m)
        .padding(.vertical, LorvexDesign.Spacing.s)
        .frame(maxWidth: .infinity, minHeight: LorvexDesign.setupTarget, alignment: .leading)
        #if os(macOS)
          .background(titleFocused ? LorvexDesign.Palette.card : LorvexDesign.Palette.insetFill, in: shape)
        #else
          .background(LorvexDesign.Palette.card, in: shape)
        #endif
        .overlay {
          if titleFocused { shape.strokeBorder(LorvexDesign.Palette.accent, lineWidth: 1.5) }
        }
        .contentShape(Rectangle())
        .onTapGesture { titleFocused = true }
        .submitLabel(.done)
        .onSubmit(save)
        .accessibilityIdentifier("today.firstTask.title")
    }

    private var submitButton: some View {
      Button(action: save) {
        Text(String(localized: "setup.first_task.add", defaultValue: "Add to Today", bundle: CoreL10n.bundle))
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity)
          #if os(iOS)
            .frame(minHeight: LorvexDesign.setupTarget - 2 * LorvexDesign.Spacing.xs)
          #endif
      }
      .buttonStyle(LorvexWorkButtonStyle())
      .disabled(title.wrappedValue.trimmedNilIfEmpty == nil)
      .accessibilityIdentifier("today.firstTask.add")
    }

    private func requestExit(_ action: @escaping () -> Void) {
      if welcome.draft.wrappedValue.hasTask {
        pendingExit = action
      } else {
        action()
      }
    }

    @ViewBuilder
    private var welcomeActions: some View {
      if let assistant = welcome.assistant {
        welcomeButton(assistant.title, icon: "sparkles") { requestExit(assistant.open) }
          .accessibilityIdentifier("setup.firstTask.assistant")
      }
      if !welcome.draft.wrappedValue.requestedSync {
        welcomeButton(
          String(localized: "setup.sync.title", defaultValue: "Sync with iCloud", bundle: CoreL10n.bundle),
          icon: "icloud", action: welcome.sync
        )
        .accessibilityIdentifier("setup.firstTask.sync")
      }
    }

    private func welcomeButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
      Button(action: action) {
        HStack(spacing: LorvexDesign.Spacing.s) {
          if !type.isAccessibilitySize {
            Image(systemName: icon).foregroundStyle(LorvexDesign.Palette.accent).accessibilityHidden(true)
          }
          Text(title)
        }
        .frame(minHeight: LorvexDesign.setupTarget)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    }

    private var skipButton: some View {
      Button(action: { requestExit(welcome.skip) }) {
        Text(String(localized: "setup.skip", defaultValue: "Skip", bundle: CoreL10n.bundle))
          .frame(minWidth: LorvexDesign.setupTarget, minHeight: LorvexDesign.setupTarget, alignment: .trailing)
          .contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .foregroundStyle(.secondary)
      .accessibilityIdentifier("setup.firstTask.skip")
    }

    private func save() {
      guard !saving, let submitted = title.wrappedValue.trimmedNilIfEmpty else { return }
      saving = true
      errorMessage = nil
      Task {
        do {
          try await create(submitted)
        } catch {
          errorMessage = UserFacingError.message(for: UserFacingError.classify(error), copy: .standard)
          saving = false
        }
      }
    }
  }
#endif
