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

  /// One literal task title, planned for the user's Today. The welcome sheet
  /// also offers the existing-plan and skip paths below the local action.
  ///
  /// Each host removes the form once its task exists: the welcome sheet closes,
  /// and Today's empty state gives way to the task. So after a successful
  /// create the form keeps its title and stays disabled until it is gone,
  /// rather than emptying its field and offering a second add on the way out.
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
    private let welcome: Welcome?
    private let create: (String) async throws -> Void
    @FocusState private var titleFocused: Bool
    @State private var inlineTitle = ""
    @State private var pendingExit: (() -> Void)?
    @State private var saving = false
    @State private var errorMessage: String?

    private var title: Binding<String> { welcome?.draft.title ?? $inlineTitle }

    public init(welcome: Welcome? = nil, create: @escaping (String) async throws -> Void) {
      self.welcome = welcome
      self.create = create
    }

    public var body: some View {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          if let welcome {
            HStack {
              if !type.isAccessibilitySize { LorvexPageLabel(welcome.context) }
              Spacer()
              skipButton(welcome)
            }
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
          TextField(
            String(localized: "capture.title.a11y", defaultValue: "Task title", bundle: CoreL10n.bundle), text: title
          )
          .focused($titleFocused)
          #if os(macOS)
            .task { if welcome != nil { titleFocused = true } }
          #endif
          .textFieldStyle(.plain)
          .font(LorvexDesign.Typography.primaryText)
          .padding(LorvexDesign.Spacing.m)
          .frame(maxWidth: .infinity, minHeight: LorvexDesign.setupTarget, alignment: .leading)
          .background {
            let shape = RoundedRectangle(cornerRadius: LorvexDesign.Radius.m)
            shape.fill(titleFocused ? LorvexDesign.Palette.card : LorvexDesign.Palette.insetFill)
              .overlay {
                shape.strokeBorder(
                  titleFocused ? LorvexDesign.Palette.accent : .secondary.opacity(0.18),
                  lineWidth: titleFocused ? 1.5 : 1)
              }
          }
          .contentShape(Rectangle())
          .onTapGesture { titleFocused = true }
          .submitLabel(.done)
          .onSubmit(save)
          .accessibilityIdentifier("today.firstTask.title")
          if let errorMessage {
            Text(errorMessage)
              .font(LorvexDesign.Typography.secondaryText)
              .foregroundStyle(.secondary)
              .accessibilityIdentifier("today.firstTask.error")
          }
          Button(action: save) {
            HStack(spacing: LorvexDesign.Spacing.s) {
              if !type.isAccessibilitySize { Image(systemName: "plus").accessibilityHidden(true) }
              Text(String(localized: "setup.first_task.add", defaultValue: "Add to Today", bundle: CoreL10n.bundle))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            #if os(iOS)
              .frame(minHeight: LorvexDesign.setupTarget - 2 * LorvexDesign.Spacing.xs)
            #endif
          }
          .buttonStyle(LorvexWorkButtonStyle())
          .disabled(title.wrappedValue.trimmedNilIfEmpty == nil)
          .accessibilityIdentifier("today.firstTask.add")
        }
        if let welcome {
          if welcome.assistant != nil {
            Divider()
            ViewThatFits(in: .horizontal) {
              HStack(spacing: LorvexDesign.Spacing.l) { welcomeActions(welcome) }
                .fixedSize(horizontal: true, vertical: false)
              VStack(alignment: .leading, spacing: 0) { welcomeActions(welcome) }
            }
          } else {
            welcomeActions(welcome)
          }
        }
      }
      .disabled(saving)
      .alert(
        welcome?.discardTitle ?? "",
        isPresented: Binding(
          get: { pendingExit != nil },
          set: { if !$0 { pendingExit = nil } }
        ), presenting: pendingExit
      ) { exit in
        Button(welcome?.discard ?? "", role: .destructive, action: exit)
        Button(String(localized: "common.cancel", defaultValue: "Cancel", bundle: CoreL10n.bundle), role: .cancel) {}
      } message: { _ in
        Text(verbatim: title.wrappedValue)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func requestExit(_ action: @escaping () -> Void) {
      if welcome?.draft.wrappedValue.hasTask == true {
        pendingExit = action
      } else {
        action()
      }
    }

    @ViewBuilder
    private func welcomeActions(_ welcome: Welcome) -> some View {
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
          #if os(iOS)
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
              .foregroundStyle(.tertiary).accessibilityHidden(true)
          #endif
        }
        .frame(minHeight: LorvexDesign.setupTarget)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    }

    private func skipButton(_ welcome: Welcome) -> some View {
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
