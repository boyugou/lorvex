#if os(macOS) || os(iOS)
  import SwiftUI

  /// The two device-specific sentences come from each app. Both use the same
  /// explanation of where data lives and the same headings.
  public struct LorvexSyncIntroduction: View {
    let minutes: Int
    let devices: String
    let turnOff: String
    @Environment(\.dynamicTypeSize) private var type

    public init(minutes: Int, devices: String, turnOff: String) {
      self.minutes = minutes
      self.devices = devices
      self.turnOff = turnOff
    }

    public var body: some View {
      VStack(alignment: .leading, spacing: LorvexDesign.Spacing.l) {
        VStack(spacing: LorvexDesign.Spacing.m) {
          if !type.isAccessibilitySize { SyncLandscape(minutes: minutes) }
          Text(
            String(localized: "setup.sync.title", defaultValue: "Sync with iCloud", bundle: CoreL10n.bundle),
            serifVoice: .pageSentence
          )
          .multilineTextAlignment(type.isAccessibilitySize ? .leading : .center)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: type.isAccessibilitySize ? .leading : .center)

        point(
          "arrow.triangle.2.circlepath",
          String(
            localized: "setup.sync.devices.title", defaultValue: "The same on every device", bundle: CoreL10n.bundle),
          devices)
        point(
          "lock.icloud",
          String(localized: "setup.sync.private.title", defaultValue: "Private to you", bundle: CoreL10n.bundle),
          String(
            localized: "setup.sync.private.detail",
            defaultValue: "Stored encrypted in your own iCloud account. Lorvex has no server of its own.",
            bundle: CoreL10n.bundle))
        point(
          "switch.2",
          String(localized: "setup.sync.off.title", defaultValue: "Off whenever you like", bundle: CoreL10n.bundle),
          turnOff)
      }
    }

    private func point(_ symbol: String, _ title: String, _ detail: String) -> some View {
      HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.m) {
        if !type.isAccessibilitySize {
          Image(systemName: symbol)
            .font(.body.weight(.medium))
            .frame(width: 24)
            .foregroundStyle(LorvexDesign.Palette.taskMetadata)
            .accessibilityHidden(true)
        }
        VStack(alignment: .leading, spacing: LorvexDesign.Spacing.xs) {
          Text(title).font(LorvexDesign.Typography.primaryEmphasis)
          Text(detail)
            .font(LorvexDesign.Typography.secondaryText)
            .foregroundStyle(LorvexDesign.Palette.taskMetadata)
        }
        .fixedSize(horizontal: false, vertical: true)
      }
      .accessibilityElement(children: .combine)
    }
  }

  /// The same day's light and completed task on a laptop, tablet and phone.
  private struct SyncLandscape: View {
    let minutes: Int
    @Environment(\.colorScheme) private var scheme
    private var ink: Color {
      scheme == .dark ? LorvexDesign.Palette.Sky.mist : LorvexDesign.Palette.Sky.ridge
    }

    var body: some View {
      ZStack(alignment: .bottom) {
        VStack(spacing: 0) {
          screen(width: 142, height: 88, landscapeWidth: 117)
          Capsule().fill(ink.opacity(0.7)).frame(width: 163, height: 4)
        }
        HStack(alignment: .bottom, spacing: 0) {
          screen(width: 53, height: 71, landscapeWidth: 88)
          Spacer()
          screen(width: 31, height: 58, landscapeWidth: 74)
        }
        .offset(y: 5)
      }
      .frame(width: 202, height: 98)
      .padding(.bottom, LorvexDesign.Spacing.xs)
      .accessibilityHidden(true)
      .allowsHitTesting(false)
    }

    private func screen(width: CGFloat, height: CGFloat, landscapeWidth: CGFloat) -> some View {
      let outline = RoundedRectangle(cornerRadius: LorvexDesign.Radius.s, style: .continuous)
      let line = width > 100 ? 62.0 : width * 0.44
      return VStack(spacing: LorvexDesign.Spacing.xs) {
        LorvexDayLandscape(minutes: minutes)
          .frame(width: landscapeWidth, height: landscapeWidth * 68 / 180)
          .scaleEffect(min(1, width * 1.5 / landscapeWidth))
          .frame(width: width - 5)
          .clipped()
        HStack(spacing: LorvexDesign.Spacing.xxs) {
          let mark: CGFloat = width > 100 ? 9 : 6
          Image(systemName: "checkmark.circle.fill")
            .resizable()
            .frame(width: mark, height: mark)
            .foregroundStyle(ink)
          Capsule().fill(ink.opacity(0.35)).frame(width: line, height: 2.5)
        }
      }
      .frame(width: width, height: height)
      .background(ink.opacity(0.06), in: outline)
      .background(LorvexDesign.Palette.card, in: outline)
      .overlay(outline.strokeBorder(ink.opacity(0.76), lineWidth: 2))
    }
  }
#endif
