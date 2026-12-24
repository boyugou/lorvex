import LorvexCore
import SwiftUI

struct MobileSettingsAppearanceSection: View {
  @AppStorage(AppAppearance.preferenceKey) private var appearanceRaw = AppAppearance.system.rawValue
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    Section {
      if dynamicTypeSize.isAccessibilitySize {
        ForEach(AppAppearance.allCases) { option in
          choice(option, compact: false)
        }
      } else {
        HStack(alignment: .top, spacing: LorvexDesign.Spacing.m) {
          ForEach(AppAppearance.allCases) { option in
            choice(option, compact: true)
          }
        }
        .padding(LorvexDesign.Spacing.s)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
      }
    } header: {
      Text(
        String(
          localized: "settings.section.appearance", defaultValue: "Appearance",
          table: "Localizable", bundle: MobileL10n.bundle))
    }
  }

  private func choice(_ option: AppAppearance, compact: Bool) -> some View {
    let selected = option == (AppAppearance(rawValue: appearanceRaw) ?? .system)
    return Button {
      appearanceRaw = option.rawValue
    } label: {
      if compact {
        VStack(spacing: LorvexDesign.Spacing.s) {
          AppearanceSample(option: option, selected: selected)
          HStack(spacing: LorvexDesign.Spacing.xs) {
            if selected {
              Image(systemName: "checkmark")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tint)
            }
            Text(option.mobileSettingsLabel)
          }
          .font(LorvexDesign.Typography.secondaryText)
          .fontWeight(selected ? .semibold : .regular)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
      } else {
        HStack {
          Label(option.mobileSettingsLabel, systemImage: option.symbolName)
          Spacer()
          if selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
        }
        .contentShape(Rectangle())
      }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(option.mobileSettingsLabel)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("mobileSettings.appearance.\(option.rawValue)")
  }
}

/// A single ridge continues through both halves of the System swatch.
private struct AppearanceSample: View {
  let option: AppAppearance
  let selected: Bool

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: LorvexDesign.Radius.m, style: .continuous)
    ZStack {
      if option != .dark {
        landscape(.light)
      }
      if option != .light {
        landscape(.dark)
          .mask(alignment: .trailing) {
            GeometryReader { proxy in
              Rectangle()
                .frame(width: proxy.size.width * (option == .system ? 0.5 : 1))
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
          }
      }
    }
    .frame(maxWidth: 174)
    .frame(height: 66)
    .clipShape(shape)
    .overlay {
      shape.strokeBorder(.primary.opacity(0.11), lineWidth: 1)
      if selected {
        shape.inset(by: -3).strokeBorder(.tint, lineWidth: 2)
      }
    }
    .accessibilityHidden(true)
  }

  private func landscape(_ scheme: ColorScheme) -> some View {
    let isLight = scheme == .light
    return LorvexDayLandscape(minutes: isLight ? 510 : 0)
      .padding(.horizontal, LorvexDesign.Spacing.xs)
      .background {
        LinearGradient(
          colors: [
            (isLight ? LorvexDesign.Palette.Sky.day : LorvexDesign.Palette.Sky.moon).opacity(0.22),
            .clear,
          ],
          startPoint: .top, endPoint: .bottom
        )
        .background(LorvexDesign.Palette.card)
      }
      .environment(\.colorScheme, scheme)
  }
}

extension AppAppearance {
  fileprivate var mobileSettingsLabel: String {
    switch self {
    case .system:
      String(
        localized: "settings.appearance.system", defaultValue: "System", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .light:
      String(
        localized: "settings.appearance.light", defaultValue: "Light", table: "Localizable",
        bundle: MobileL10n.bundle)
    case .dark:
      String(
        localized: "settings.appearance.dark", defaultValue: "Dark", table: "Localizable",
        bundle: MobileL10n.bundle)
    }
  }
}
