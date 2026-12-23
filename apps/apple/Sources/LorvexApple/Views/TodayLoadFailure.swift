import LorvexCore

extension AppStore {
  /// Today when it could not be read and there is no earlier day to keep on
  /// screen: the reason and a retry, in place of a day that would say nothing
  /// is planned.
  func todayLoadFailureState(style: LorvexEmptyStatePanelStyle = .panel) -> LorvexEmptyStateModel? {
    guard !todayStorage.holdsDay, let message = todayStorage.loadFailure else { return nil }
    return LorvexEmptyStateModel(
      title: String(
        localized: "today.load_failed.title", defaultValue: "Couldn’t Load Today",
        table: "Localizable", bundle: LorvexL10n.bundle),
      message: message,
      systemImage: "exclamationmark.triangle",
      tint: LorvexDesign.Palette.warning,
      style: style,
      action: LorvexEmptyStateAction(
        title: String(
          localized: "common.try_again", defaultValue: "Try Again",
          table: "Localizable", bundle: LorvexL10n.bundle),
        systemImage: "arrow.clockwise",
        style: .primary
      ) { [weak self] in
        // The panel leaves while the retry runs, and a failure brings it back.
        self?.todayStorage.loadFailure = nil
        Task { await self?.refresh() }
      })
  }
}
