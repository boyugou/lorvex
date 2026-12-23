#if os(iOS) || os(macOS)
  import EventKit
  import SwiftUI

  /// Offers the system calendar on the page its events would fill. The host
  /// shows it while the system has never asked for access
  /// (``systemHasNotAsked``), so an answer there, either way, ends it, as Not
  /// Now does.
  public struct LorvexCalendarOffer: View {
    private let turnOn: () async -> Void
    private let dismiss: () -> Void
    @State private var isTurningOn = false

    /// The preference both apps keep once someone has said Not Now.
    public nonisolated static let dismissedKey = "calendar.offerDismissed"

    public static var systemHasNotAsked: Bool {
      EKEventStore.authorizationStatus(for: .event) == .notDetermined
    }

    public init(turnOn: @escaping () async -> Void, dismiss: @escaping () -> Void) {
      self.turnOn = turnOn
      self.dismiss = dismiss
    }

    public var body: some View {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: LorvexDesign.Spacing.l) {
          words.frame(idealWidth: 420, maxWidth: .infinity, alignment: .leading)
          buttons
        }
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.m) {
          words
          buttons.frame(maxWidth: .infinity, alignment: .trailing)
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityIdentifier("calendar.offer")
    }

    private var words: some View {
      HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.m) {
        // On the Mac the page's own calendar glyph stands right above.
        #if os(iOS)
          Image(systemName: "calendar")
            .font(LorvexDesign.Typography.primaryEmphasis)
            .foregroundStyle(.tint)
            .accessibilityHidden(true)
        #endif
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xxs) {
          Text(
            String(
              localized: "calendar.offer.title", defaultValue: "Show your calendar events here", bundle: CoreL10n.bundle
            )
          )
          .font(LorvexDesign.Typography.primaryEmphasis)
          .accessibilityAddTraits(.isHeader)
          Text(
            String(
              localized: "calendar.offer.detail",
              defaultValue:
                "Import event titles, times, locations, notes, and recurrence details for planning. Calendar data may be available to connected assistants.",
              bundle: CoreL10n.bundle)
          )
          .font(LorvexDesign.Typography.secondaryText)
          .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
      }
    }

    private var buttons: some View {
      HStack(spacing: LorvexDesign.Spacing.s) {
        Button(
          String(localized: "calendar.offer.not_now", defaultValue: "Not Now", bundle: CoreL10n.bundle), action: dismiss
        )
        .accessibilityIdentifier("calendar.offer.notNow")
        Button(String(localized: "calendar.offer.turn_on", defaultValue: "Turn On", bundle: CoreL10n.bundle)) {
          isTurningOn = true
          Task {
            await turnOn()
            isTurningOn = false
          }
        }
        .accessibilityIdentifier("calendar.offer.turnOn")
      }
      .buttonStyle(.bordered)
      .fixedSize()
      .disabled(isTurningOn)
    }
  }
#endif
