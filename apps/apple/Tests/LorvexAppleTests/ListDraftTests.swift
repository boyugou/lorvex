import Foundation
import LorvexCore
import Testing

@testable import LorvexApple

extension ListDraft {
  /// A draft of a new list with `name` and `description` typed in.
  static func new(named name: String, description: String = "") -> ListDraft {
    let draft = ListDraft()
    draft.name = name
    draft.description = description
    return draft
  }
}

/// Two windows can each show a list sheet at once: an Edit List sheet in one
/// and a New List sheet in the other. Each sheet's draft is its own, so
/// saving one writes only what that sheet shows.
@MainActor
@Test
func listSheetsInTwoWindowsSaveTheirOwnForms() async throws {
  let core = try await makeSeededInMemoryCore()
  let store = AppStore(core: core)
  await store.refresh()
  let list = try #require(store.lists?.lists.first { $0.id == LorvexPreviewSeedID.appleNativeList })

  let edit = ListDraft(editing: list)
  edit.name = "Apple Platform"
  let create = ListDraft.new(named: "Fieldwork", description: "Survey kit")
  let createdID = try #require(await store.createList(from: create))
  #expect(await store.updateList(from: edit))

  let edited = try await core.getList(id: list.id)
  #expect(edited.name == "Apple Platform")
  #expect(edited.description == list.description)
  let created = try await core.getList(id: createdID)
  #expect(created.name == "Fieldwork")
  #expect(created.description == "Survey kit")
  #expect(edit.name == "Apple Platform")
  #expect(create.name == "Fieldwork")
}

@MainActor
@Test
func aListDraftForANewListIsNotSavedAsAnEdit() async throws {
  let store = AppStore(core: try await makeSeededInMemoryCore())
  await store.refresh()
  let before = store.lists?.lists.map(\.id)

  let draft = ListDraft.new(named: "Fieldwork")
  #expect(!(await store.updateList(from: draft)))
  #expect(draft.saveState == .editing)
  #expect(store.lists?.lists.map(\.id) == before)
}
