/// How far a sheet's draft has come towards being saved. A sheet takes no
/// more input once it has left `.editing`: while the save runs, and for good
/// once it succeeded, as the sheet slides away.
enum DraftSaveState: Equatable {
  case editing
  case saving
  case saved

  /// Whether a save is running or has succeeded.
  var isSubmitted: Bool { self != .editing }
}
