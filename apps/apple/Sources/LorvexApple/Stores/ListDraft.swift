import Foundation
import LorvexCore
import Observation

/// The form of a New List or Edit List sheet: the list's name, description,
/// icon and color as they are being typed.
///
/// Each sheet owns its own draft, made when the sheet is requested and handed
/// to it in the value that presents it. Two windows with list sheets open
/// therefore never write into each other's form, and a sheet that saved keeps
/// drawing what it saved while it slides away, because nothing else writes
/// to its draft. The store reads a draft only when it saves one
/// (``AppStore/createList(from:)``, ``AppStore/updateList(from:)``), and
/// records in ``saveState`` how that save went.
@MainActor
@Observable
final class ListDraft: Identifiable {
  let id = UUID()
  var name: String
  var description: String
  /// SF Symbol name (or emoji glyph); nil uses the default folder glyph.
  var icon: String?
  /// `#RRGGBB` hex; nil uses the app accent.
  var color: String?
  /// The list being edited; nil while the draft holds a new list.
  let editedList: LorvexList?
  /// The edited list's stored name and its fields as the sheet opened with
  /// them, text trimmed; nil for a new list. Saving an edit writes only the
  /// fields that differ from it, so a field another writer changed while the
  /// sheet was open keeps that change.
  let baseline: Baseline?
  /// How far the draft's save has come. The store saves a draft only while
  /// it is `.editing`, so a second press during a save, or after it, does
  /// nothing; a failed save returns it to `.editing`.
  var saveState = DraftSaveState.editing

  struct Baseline: Equatable {
    var storedName: String
    var name: String
    var description: String
    var icon: String?
    var color: String?
  }

  /// An empty draft for a new list.
  init() {
    name = ""
    description = ""
    icon = nil
    color = nil
    editedList = nil
    baseline = nil
  }

  /// A draft filled from `list`, for editing it.
  init(editing list: LorvexList) {
    name = list.displayName
    description = list.description ?? ""
    icon = list.icon
    color = list.color
    editedList = list
    baseline = Baseline(
      storedName: list.name,
      name: list.displayName.trimmingCharacters(in: .whitespacesAndNewlines),
      description: (list.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
      icon: list.icon,
      color: list.color)
  }

  /// The name as it is saved: without leading or trailing whitespace.
  var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  /// Whether Cancel would lose a changed name or description.
  var holdsWriting: Bool {
    trimmedName != baseline?.name ?? ""
      || description.trimmingCharacters(in: .whitespacesAndNewlines) != baseline?.description ?? ""
  }
}
