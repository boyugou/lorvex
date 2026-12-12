import Foundation
import GRDB
import LorvexDomain
import LorvexRuntime
import LorvexStore
import LorvexSync
import LorvexWorkflow

extension SwiftLorvexCoreService {
  public func loadHabits(date: String) async throws -> HabitCatalogSnapshot {
    try read { db in
      try Self.loadHabitsSnapshot(db, date: date)
    }
  }

  public func loadActiveHabit(id: LorvexHabit.ID, date: String) async throws -> LorvexHabit? {
    try read { db in
      guard let row = try Self.habitColumnRow(db, id: id) else { return nil }
      let habit = try Self.mapHabitRow(db, row: row, date: date)
      return habit.archived ? nil : habit
    }
  }

  public func loadArchivedHabits(date: String) async throws -> HabitCatalogSnapshot {
    try read { db in
      try Self.loadHabitsSnapshot(db, date: date, archived: true)
    }
  }
}
