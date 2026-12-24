#if os(macOS) || os(iOS)
  import SwiftUI

  /// Editing the estimate never resizes an existing reservation. Its length
  /// stays visible while the estimate changes, even when the two are equal.
  public struct LorvexEstimateControl: View {
    private typealias Choices = LorvexTaskFieldChoices
    @Binding private var text: String
    private var unit: String {
      String(
        localized: "task_detail.metadata.minutes_unit", defaultValue: "min", table: "Localizable",
        bundle: CoreL10n.bundle)
    }
    private let reservation: String?
    private let select: (Int) -> Void
    @FocusState private var typing: Bool
    @State private var selection: TextSelection?
    #if os(macOS)
      private let digitWidth: CGFloat = 14
    #else
      @ScaledMetric(relativeTo: .largeTitle) private var digitWidth: CGFloat = 22
    #endif
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(
      text: Binding<String>, scheduledMinutes: Int?, select: @escaping (Int) -> Void
    ) {
      _text = text
      let scheduledLabel = String(
        localized: "task_detail.estimate.scheduled", defaultValue: "On calendar", table: "Localizable",
        bundle: CoreL10n.bundle)
      self.select = select
      reservation = scheduledMinutes.map { scheduledLabel + " · " + LorvexDurationFormat.minutes($0) }
    }

    private var minutes: Int? { Choices.estimate(from: text) }
    private var invalid: Bool { minutes == nil && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    public var body: some View {
      VStack(spacing: LorvexDesign.Spacing.m) {
        if typeSize.isAccessibilitySize {
          number
          HStack(spacing: LorvexDesign.Spacing.l) {
            minus
            plus
          }
        } else {
          HStack(spacing: LorvexDesign.Spacing.xs) {
            minus
            number
            plus
          }
          .padding(LorvexDesign.Spacing.xs)
          .background(LorvexDesign.Palette.insetFill, in: Capsule())
        }
        if invalid {
          let bounds = Choices.text(forMinutes: 1) + "–" + Choices.text(forMinutes: Choices.lengthMax)
          Label(bounds + " " + unit, systemImage: "exclamationmark.circle")
            .foregroundStyle(LorvexDesign.Palette.overdue)
            .font(LorvexDesign.Typography.secondaryText)
            .accessibilityIdentifier("task.estimate.range")
        }
        if let reservation {
          Label(reservation, systemImage: "calendar")
            .font(LorvexDesign.Typography.secondaryText)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("task.estimate.reserved")
        }
        LazyVGrid(columns: columns, spacing: LorvexDesign.Spacing.s) {
          ForEach(Choices.lengthPresets, id: \.self) { preset in
            choice(preset)
          }
        }
      }
    }

    private var columns: [GridItem] {
      let count = typeSize.isAccessibilitySize ? 1 : (typeSize >= .xxLarge ? 2 : 3)
      return Array(repeating: GridItem(.flexible(), spacing: LorvexDesign.Spacing.s), count: count)
    }

    private var number: some View {
      HStack(alignment: .firstTextBaseline, spacing: LorvexDesign.Spacing.sm) {
        TextField("–", text: $text, selection: $selection)
          .textFieldStyle(.plain)
          .font(LorvexDesign.Typography.screenTitle.monospacedDigit())
          .multilineTextAlignment(.trailing)
          .frame(maxWidth: CGFloat(min(4, max(2, text.count))) * digitWidth + LorvexDesign.Spacing.s)
          .focused($typing)
          .onChange(of: typing) { _, active in
            if active { selection = TextSelection(range: text.startIndex..<text.endIndex) }
          }
          .accessibilityLabel(Choices.estimateTitle + " (" + unit + ")")
          .accessibilityIdentifier("task.estimate.minutes")
          #if os(iOS)
            .keyboardType(.numberPad)
          #endif
        Text(unit)
          .font(LorvexDesign.Typography.primaryText)
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
      }
      .padding(.vertical, LorvexDesign.Spacing.s)
      .frame(maxWidth: .infinity)
      .background(typeSize.isAccessibilitySize ? LorvexDesign.Palette.insetFill : .clear, in: Capsule())
      .overlay {
        if typing || invalid {
          Capsule()
            .strokeBorder(invalid ? LorvexDesign.Palette.overdue : LorvexDesign.Palette.accent, lineWidth: 2)
            .allowsHitTesting(false)
        }
      }
      .contentShape(Rectangle())
      .onTapGesture { typing = true }
    }

    private var minus: some View { step(-Choices.lengthStep).disabled(minutes == nil) }
    private var plus: some View { step(Choices.lengthStep).disabled(invalid || minutes == Choices.lengthMax) }

    private func step(_ delta: Int) -> some View {
      Button {
        choose(Choices.length(minutes ?? 0, steppedBy: delta))
      } label: {
        Image(systemName: delta > 0 ? "plus" : "minus")
          .frame(width: controlSize, height: controlSize)
          .background(
            typeSize.isAccessibilitySize ? LorvexDesign.Palette.insetFill : LorvexDesign.Palette.card, in: Circle()
          )
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Choices.lengthStepAccessibilityLabel(delta: delta))
    }

    private var controlSize: CGFloat {
      #if os(macOS)
        32
      #else
        44
      #endif
    }

    private func choose(_ value: Int) {
      typing = false
      select(value)
    }

    private func choice(_ preset: Int) -> some View {
      let selected = minutes == preset
      let shape = Capsule()
      return Button {
        choose(preset)
      } label: {
        Text(LorvexDurationFormat.minutes(preset))
          .font(LorvexDesign.Typography.primaryText)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, minHeight: controlSize)
          .background(selected ? LorvexDesign.Palette.selectionFill : LorvexDesign.Palette.insetFill, in: shape)
          .overlay {
            if selected { shape.strokeBorder(LorvexDesign.Palette.accent, lineWidth: 2) }
          }
          .contentShape(shape)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(LorvexDurationFormat.minutes(preset, style: .spoken))
      .accessibilityAddTraits(selected ? .isSelected : [])
      .accessibilityIdentifier("task.estimate.preset.\(preset)")
    }
  }
#endif
