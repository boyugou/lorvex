import SwiftUI

extension View {
  /// Medium and large detents for an editor sheet: medium keeps a quick edit
  /// compact, large gives a denser form room without switching entry-point
  /// behavior. At accessibility text sizes the sheet opens at large only.
  ///
  /// `cardHeight` replaces the medium detent with a fixed first detent: for a
  /// sheet whose form fills far less than half a screen, so it does not open
  /// mostly empty, and for a sheet that shows as a card in a regular-width
  /// window. There medium is a card about 360 pt tall while the keyboard is
  /// up, which cuts the end of a long form once its text runs tall, as Telugu
  /// and Tamil do. Pass the height in points the form needs at the default
  /// text size; the detent grows with Dynamic Type, and the system limits it
  /// to the room above the keyboard.
  /// For a single focused field, disable expansion so the keyboard cannot
  /// promote the card to full height. Accessibility sizes still get the full sheet.
  func mobileCompactEditorSheetPresentation(cardHeight: CGFloat? = nil, allowsExpansion: Bool = true) -> some View {
    modifier(
      MobileEditorSheetPresentation(
        opensFullHeight: false, cardHeight: cardHeight, allowsExpansion: allowsExpansion))
  }

  /// Large only, for deep editors whose content is navigational or
  /// scroll-heavy and should not open as a cramped half sheet.
  func mobileFullEditorSheetPresentation() -> some View {
    mobileEditorSheetPresentation(opensFullHeight: true)
  }

  /// The compact presentation, or the full one when `opensFullHeight` is true;
  /// for a sheet whose content decides which it needs.
  func mobileEditorSheetPresentation(
    opensFullHeight: Bool, cardHeight: CGFloat? = nil, expandsForNavigation: Bool = false
  ) -> some View {
    modifier(
      MobileEditorSheetPresentation(
        opensFullHeight: opensFullHeight, cardHeight: cardHeight, expandsForNavigation: expandsForNavigation))
  }
}

/// The detents an editor sheet offers. A half-height sheet shows too little of
/// its content once text is at an accessibility size, so those sizes open at
/// large only, whatever the sheet asked for. Otherwise a sheet that gives a
/// `cardHeight` takes it, scaled by `textScale`, as its first detent, and any
/// other sheet takes medium.
enum MobileEditorSheetDetents {
  nonisolated static func detents(
    opensFullHeight: Bool, isAccessibilitySize: Bool, cardHeight: CGFloat?, textScale: CGFloat,
    allowsExpansion: Bool = true
  ) -> Set<PresentationDetent> {
    if opensFullHeight || isAccessibilitySize { return [.large] }
    if let cardHeight {
      let card = PresentationDetent.height(cardHeight * textScale)
      return allowsExpansion ? [card, .large] : [card]
    }
    return [.medium, .large]
  }
}

/// Detents, drag indicator, margins and background shared by every editor
/// sheet. A sheet inherits the readable-width content margin of the screen
/// that presents it, which is sized from that screen's width rather than the
/// sheet's, so the sheet's lists and forms go back to the system margins
/// (``mobileSystemContentMargins``).
///
/// A sheet with the compact presentation takes a thick material as its
/// background. The system's default below full height is clear glass, and a
/// form or list draws no background of its own on it, so the presenting
/// screen's rows would show through behind the sheet's fields and placeholder
/// text. The sheet keeps the material at accessibility text sizes, where it
/// opens at large only, so its background does not change with the text
/// size. A sheet with the full presentation keeps the system background.
private struct MobileEditorSheetPresentation: ViewModifier {
  let opensFullHeight: Bool
  let cardHeight: CGFloat?
  var allowsExpansion = true
  // Change only the detents on push. Switching the background branch
  // would recreate the navigation stack and reset its list on return.
  var expandsForNavigation = false
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 1

  func body(content: Content) -> some View {
    let sheet =
      content
      .mobileSystemContentMargins()
      .presentationDetents(
        MobileEditorSheetDetents.detents(
          opensFullHeight: opensFullHeight || expandsForNavigation,
          isAccessibilitySize: dynamicTypeSize.isAccessibilitySize,
          cardHeight: cardHeight, textScale: textScale, allowsExpansion: allowsExpansion)
      )
      .presentationDragIndicator(.visible)
    if opensFullHeight {
      sheet
    } else {
      sheet.presentationBackground(.thickMaterial)
    }
  }
}

/// Read the draft at the moment of cancellation, even with the keyboard up.
struct MobileDraftCancelButton: View {
  let requiresConfirmation: () -> Bool
  let discard: () -> Void
  @State private var confirmsDiscard = false

  var body: some View {
    let cancel = String(
      localized: "common.cancel", defaultValue: "Cancel",
      table: "Localizable", bundle: MobileL10n.bundle)
    Button(cancel) {
      if requiresConfirmation() { confirmsDiscard = true } else { discard() }
    }
    // The system closes a sheet on Escape only while nothing in it would be lost.
    .keyboardShortcut(.cancelAction)
    .alert(
      String(
        localized: "capture.discard_title", defaultValue: "Discard unsaved changes?",
        table: "Localizable", bundle: MobileL10n.bundle),
      isPresented: $confirmsDiscard
    ) {
      Button(
        String(
          localized: "capture.discard", defaultValue: "Discard",
          table: "Localizable", bundle: MobileL10n.bundle),
        role: .destructive, action: discard)
      Button(
        String(
          localized: "common.keep_editing", defaultValue: "Keep Editing",
          table: "Localizable", bundle: MobileL10n.bundle),
        role: .cancel
      ) {}
    }
  }
}
