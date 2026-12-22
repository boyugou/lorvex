import Foundation
import GRDB
import LorvexDomain
import XCTest

@testable import LorvexStore

/// Ports `repositories/task/read/tests/search.rs`,
/// `repositories/task/read/tests/trigram.rs`, and
/// `repositories/task/read/tests/fts_schema.rs`.
final class TaskRepoSearchTests: XCTestCase {

  /// Mirrors the Rust `insert_task` test helper. A `nil` `listId` falls
  /// through to a once-seeded `default-list`.
  private func insertTask(
    _ db: Database, _ id: String, _ title: String, _ status: String,
    dueDate: String? = nil, plannedDate: String? = nil,
    priority: Int64? = nil, listId: String? = nil
  ) throws {
    let resolved: String
    if let listId {
      resolved = listId
    } else {
      try insertList(db, "default-list", "Default")
      resolved = "default-list"
    }
    try db.execute(
      sql: """
        INSERT INTO tasks (id, title, status, due_date, planned_date, priority, list_id, \
        version, created_at, updated_at, completed_at, defer_count) \
        VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, \
        '0000000000000_0000_0000000000000000', '2026-01-01T00:00:00.000Z', \
        '2026-01-01T00:00:00.000Z', \
        CASE WHEN ?3 = 'completed' THEN '2026-01-01T00:00:00.000Z' END, 0)
        """,
      arguments: [id, title, status, dueDate, plannedDate, priority, resolved])
  }

  private func insertList(_ db: Database, _ id: String, _ name: String) throws {
    try db.execute(
      sql: """
        INSERT OR IGNORE INTO lists (id, name, version, created_at, updated_at) \
        VALUES (?1, ?2, '0000000000000_0000_0000000000000000', \
                '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z')
        """,
      arguments: [id, name])
  }

  private func pred(
    _ query: String, status: [String]? = nil, lists: [String]? = nil, tags: [String]? = nil
  ) -> SearchPredicate {
    SearchPredicate(query: query, statusFilter: status, listFilter: lists, tagFilter: tags)
  }

  // ── FTS-only (search_tasks) ──────────────────────────────────

  func testSearchFindsByTitle() throws {
    let store = try TestSupport.freshStore()
    let tasks = try store.writer.write { db -> [TaskRow] in
      try self.insertTask(db, "t1", "Buy groceries", "open", priority: 2)
      try self.insertTask(db, "t2", "Write report", "open", priority: 1)
      return try TaskRepo.Search.searchTasks(
        db, predicate: self.pred("groceries"), page: .default)
    }
    XCTAssertEqual(tasks.count, 1)
    XCTAssertEqual(tasks[0].core.id, "t1")
  }

  func testSearchEmptyQueryReturnsEmpty() throws {
    let store = try TestSupport.freshStore()
    let tasks = try store.writer.write { db -> [TaskRow] in
      try self.insertTask(db, "t1", "Buy groceries", "open", priority: 2)
      return try TaskRepo.Search.searchTasks(db, predicate: self.pred(""), page: .default)
    }
    XCTAssertTrue(tasks.isEmpty)
  }

  func testSearchWithStatusFilter() throws {
    let store = try TestSupport.freshStore()
    let tasks = try store.writer.write { db -> [TaskRow] in
      try self.insertTask(db, "t1", "Buy groceries", "open", priority: 2)
      try self.insertTask(db, "t2", "Buy milk", "completed", priority: 1)
      return try TaskRepo.Search.searchTasks(
        db, predicate: self.pred("Buy", status: ["open"]), page: .default)
    }
    XCTAssertEqual(tasks.count, 1)
    XCTAssertEqual(tasks[0].core.id, "t1")
  }

  /// Status is the primary sort; BM25 is the within-bucket tiebreaker. An
  /// open task ranks above a completed task regardless of BM25 strength.
  func testSearchRanksStatusPrimaryOverBm25() throws {
    let store = try TestSupport.freshStore()
    let tasks = try store.writer.write { db -> [TaskRow] in
      try self.insertTask(db, "completed-exact", "weekly-report", "completed", priority: 1)
      try self.insertTask(
        db, "open-diluted", "Misc notes and the weekly-report attachment link", "open",
        priority: 2)
      return try TaskRepo.Search.searchTasks(
        db, predicate: self.pred("weekly-report"), page: .default)
    }
    XCTAssertEqual(tasks.count, 2)
    XCTAssertEqual(tasks[0].core.id, "open-diluted")
    XCTAssertEqual(tasks[1].core.id, "completed-exact")
  }

  // ── LIKE fallback ranking (CJK) ──────────────────────────────

  func testSearchLikeFallbackRanksExactTitleMatchAboveBodyMatch() throws {
    let store = try TestSupport.freshStore()
    let result = try store.writer.write { db -> TaskRepo.Search.Result in
      try self.insertTask(db, "t-body", "Shopping list", "open", priority: 2)
      try db.execute(
        sql: "UPDATE tasks SET body = '周末去市场买草莓和其他水果' WHERE id = 't-body'")
      try self.insertTask(db, "t-title", "草莓", "open", priority: 2)
      return try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("草莓"), page: .default)
    }
    XCTAssertEqual(result.totalMatching, 2)
    XCTAssertEqual(result.rows.count, 2)
    XCTAssertEqual(result.rows[0].core.id, "t-title")
    XCTAssertEqual(result.rows[1].core.id, "t-body")
  }

  func testSearchLikeFallbackRanksTitleAboveAiNotes() throws {
    let store = try TestSupport.freshStore()
    let result = try store.writer.write { db -> TaskRepo.Search.Result in
      try self.insertTask(db, "t-ai", "Weekly review", "open", priority: 2)
      try db.execute(
        sql:
          "UPDATE tasks SET ai_notes = 'User mentioned 項目 priorities during standup.' "
          + "WHERE id = 't-ai'")
      try self.insertTask(db, "t-title", "項目 kickoff agenda", "open", priority: 2)
      return try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("項目"), page: .default)
    }
    XCTAssertEqual(result.totalMatching, 2)
    XCTAssertEqual(result.rows.count, 2)
    XCTAssertEqual(result.rows[0].core.id, "t-title")
    XCTAssertEqual(result.rows[1].core.id, "t-ai")
  }

  // ── LIKE fallback count saturation (pagination) ──────────────

  /// Regression: when more matches exist than the count cap, the LIKE-fallback
  /// count reports `cap + 1` (a "more may exist" sentinel) rather than clamping
  /// to the cap. That keeps `consumed < totalMatching` true at the cap
  /// boundary, so pagination leaves `truncated` set and `nextOffset` non-nil
  /// instead of a client stopping early. Below the cap the exact count stands.
  func testSearchLikeFallbackCountSaturatesAboveCap() throws {
    let store = try TestSupport.freshStore()
    let (saturated, exact) = try store.writer.write {
      db -> (TaskRepo.Search.Result, TaskRepo.Search.Result) in
      for i in 0..<4 {
        try self.insertTask(db, "t\(i)", "alpha item \(i)", "open", priority: 2)
      }
      let saturated = try TaskRepo.Search.searchTasksLike(
        db, rawQuery: "alpha", pred: self.pred("alpha"),
        page: Pagination(limit: 2, offset: 0), countCap: 2)
      let exact = try TaskRepo.Search.searchTasksLike(
        db, rawQuery: "alpha", pred: self.pred("alpha"),
        page: Pagination(limit: 2, offset: 0), countCap: 10)
      return (saturated, exact)
    }
    // 4 rows match, cap 2 → count scans cap+1 and reports the sentinel 3 (> cap):
    // consumed(2) < totalMatching(3), so more pages remain.
    XCTAssertEqual(saturated.totalMatching, 3)
    XCTAssertEqual(saturated.rows.count, 2)
    // Below the cap the exact count is returned unchanged.
    XCTAssertEqual(exact.totalMatching, 4)
  }

  // ── Tag display_name matching (FTS + trigram) ────────────────

  func testSearchFtsMatchesTagDisplayName() throws {
    let store = try TestSupport.freshStore()
    try store.writer.write { db in
      try self.insertTask(db, "t1", "Q2 planning session", "open", priority: 2)
      try db.execute(
        sql: """
          INSERT INTO tags (id, display_name, lookup_key, version, created_at, updated_at) \
          VALUES ('tag-budget', 'budget', 'budget', \
                  '0000000000000_0000_0000000000000000', '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z')
          """)
      try db.execute(
        sql: """
          INSERT INTO task_tags (task_id, tag_id, version, created_at) \
          VALUES ('t1', 'tag-budget', \
                  '0000000000000_0000_0000000000000000', '2026-01-01T00:00:00Z')
          """)
    }
    try store.writer.read { db in
      let rows = try TaskRepo.Search.searchTasks(
        db, predicate: self.pred("budget"), page: .default)
      XCTAssertEqual(rows.count, 1, "FTS should find the task via its #budget tag")
      XCTAssertEqual(rows[0].core.id, "t1")

      let result = try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("budget"), page: .default)
      XCTAssertEqual(result.rows.count, 1)
      XCTAssertEqual(result.rows[0].core.id, "t1")
      XCTAssertEqual(result.totalMatching, 1)
    }
  }

  func testSearchTrigramMatchesCjkTagDisplayName() throws {
    let store = try TestSupport.freshStore()
    let result = try store.writer.write { db -> TaskRepo.Search.Result in
      try self.insertTask(db, "t1", "Q2 planning session", "open", priority: 2)
      try db.execute(
        sql: """
          INSERT INTO tags (id, display_name, lookup_key, version, created_at, updated_at) \
          VALUES ('tag-budget-cjk', '预算管理', '预算管理', \
                  '0000000000000_0000_0000000000000000', '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z')
          """)
      try db.execute(
        sql: """
          INSERT INTO task_tags (task_id, tag_id, version, created_at) \
          VALUES ('t1', 'tag-budget-cjk', \
                  '0000000000000_0000_0000000000000000', '2026-01-01T00:00:00Z')
          """)
      return try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("预算管"), page: .default)
    }
    XCTAssertEqual(result.rows.count, 1)
    XCTAssertEqual(result.rows[0].core.id, "t1")
    XCTAssertEqual(result.totalMatching, 1)
  }

  func testFtsTagRenameRefreshesIndexedText() throws {
    let store = try TestSupport.freshStore()
    try store.writer.write { db in
      try self.insertTask(db, "t1", "Planning session", "open", priority: 2)
      try db.execute(
        sql: """
          INSERT INTO tags (id, display_name, lookup_key, version, created_at, updated_at) \
          VALUES ('tag-old', 'oldname', 'oldname', \
                  '0000000000000_0000_0000000000000000', '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z')
          """)
      try db.execute(
        sql: """
          INSERT INTO task_tags (task_id, tag_id, version, created_at) \
          VALUES ('t1', 'tag-old', \
                  '0000000000000_0000_0000000000000000', '2026-01-01T00:00:00Z')
          """)
    }
    try store.writer.write { db in
      let before = try TaskRepo.Search.searchTasks(
        db, predicate: self.pred("oldname"), page: .default)
      XCTAssertEqual(before.count, 1, "initial tag name should be indexed")

      try db.execute(sql: "UPDATE tags SET display_name = 'newname' WHERE id = 'tag-old'")

      let oldAfter = try TaskRepo.Search.searchTasks(
        db, predicate: self.pred("oldname"), page: .default)
      XCTAssertEqual(oldAfter.count, 0, "renamed tag must no longer match the old name via FTS")

      let newAfter = try TaskRepo.Search.searchTasks(
        db, predicate: self.pred("newname"), page: .default)
      XCTAssertEqual(newAfter.count, 1, "renamed tag must match the new name via FTS")
    }
  }

  func testFtsTagUnlinkRemovesFromIndex() throws {
    let store = try TestSupport.freshStore()
    try store.writer.write { db in
      try self.insertTask(db, "t1", "Planning session", "open", priority: 2)
      try db.execute(
        sql: """
          INSERT INTO tags (id, display_name, lookup_key, version, created_at, updated_at) \
          VALUES ('tag-budget', 'budget', 'budget', \
                  '0000000000000_0000_0000000000000000', '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z')
          """)
      try db.execute(
        sql: """
          INSERT INTO task_tags (task_id, tag_id, version, created_at) \
          VALUES ('t1', 'tag-budget', \
                  '0000000000000_0000_0000000000000000', '2026-01-01T00:00:00Z')
          """)
    }
    try store.writer.write { db in
      let before = try TaskRepo.Search.searchTasks(
        db, predicate: self.pred("budget"), page: .default)
      XCTAssertEqual(before.count, 1, "task should match via tag before unlink")

      try db.execute(
        sql: "DELETE FROM task_tags WHERE task_id = 't1' AND tag_id = 'tag-budget'")

      let after = try TaskRepo.Search.searchTasks(
        db, predicate: self.pred("budget"), page: .default)
      XCTAssertEqual(after.count, 0, "task should no longer match via tag after unlink")
    }
  }

  // ── CJK fallback dispatch ────────────────────────────────────

  func testSearchCjkUsesLikeFallback() throws {
    let store = try TestSupport.freshStore()
    let result = try store.writer.write { db -> TaskRepo.Search.Result in
      try self.insertTask(db, "t1", "写一个中文任务", "open", priority: 1)
      try self.insertTask(db, "t2", "Buy groceries", "open", priority: 2)
      return try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("中文"), page: .default)
    }
    XCTAssertEqual(result.rows.count, 1)
    XCTAssertEqual(result.rows[0].core.id, "t1")
    XCTAssertEqual(result.totalMatching, 1)
  }

  func testSearchCjkFindsSeveralWordsInAnyOrder() throws {
    let store = try TestSupport.freshStore()
    try store.writer.write { db in
      try self.insertTask(db, "both", "给妈妈买牛奶", "open")
      try self.insertTask(db, "phrase", "牛奶 妈妈", "open")
      try self.insertTask(db, "one", "买牛奶", "open")
      try self.insertTask(db, "ko", "회의 준비 자료", "open")
      for (query, expected) in [
        ("牛奶 妈妈", ["phrase", "both"]), ("妈妈 牛奶", ["both", "phrase"]), ("자료 회의", ["ko"]), ("牛奶 爸爸", []),
      ] {
        let result = try TaskRepo.Search.searchTasksWithFallback(db, predicate: self.pred(query), page: .default)
        XCTAssertEqual(Set(result.rows.map(\.core.id)), Set(expected), query)
        XCTAssertEqual(result.totalMatching, Int64(expected.count), query)
      }
      let ranked = try TaskRepo.Search.searchTasksWithFallback(db, predicate: self.pred("牛奶 妈妈"), page: .default)
      XCTAssertEqual(ranked.rows.first?.core.id, "phrase", "the text as typed comes first")
    }
  }

  func testSearchCjkMixedScriptQuery() throws {
    let store = try TestSupport.freshStore()
    let result = try store.writer.write { db -> TaskRepo.Search.Result in
      try self.insertTask(db, "t1", "完成 report", "open", priority: 1)
      try self.insertTask(db, "t2", "Buy groceries", "open", priority: 2)
      return try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("完成"), page: .default)
    }
    XCTAssertEqual(result.rows.count, 1)
    XCTAssertEqual(result.rows[0].core.id, "t1")
  }

  // ── Trigram (CJK 3+ char) ────────────────────────────────────

  func testSearchTrigramFindsCjkSubstringAcrossIndexedColumns() throws {
    let store = try TestSupport.freshStore()
    let result = try store.writer.write { db -> TaskRepo.Search.Result in
      try self.insertTask(db, "t-title", "写一个中文任务说明", "open", priority: 2)
      try self.insertTask(db, "t-body", "Shopping list", "open", priority: 2)
      try db.execute(
        sql:
          "UPDATE tasks SET body = '周末去市场买草莓和其他水果 中文任务说明' WHERE id = 't-body'")
      try self.insertTask(db, "t-ai", "Weekly review", "open", priority: 2)
      try db.execute(
        sql: "UPDATE tasks SET ai_notes = '中文任务说明 AI 备注' WHERE id = 't-ai'")
      try self.insertTask(db, "t-miss", "Unrelated", "open", priority: 2)
      return try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("中文任务"), page: .default)
    }
    let ids = Set(result.rows.map { $0.core.id })
    XCTAssertEqual(result.totalMatching, 3)
    XCTAssertTrue(ids.contains("t-title"))
    XCTAssertTrue(ids.contains("t-body"))
    XCTAssertTrue(ids.contains("t-ai"))
    XCTAssertFalse(ids.contains("t-miss"))
  }

  func testSearchTrigramRanksExactTitleAboveBodyAboveAiNotes() throws {
    let store = try TestSupport.freshStore()
    let result = try store.writer.write { db -> TaskRepo.Search.Result in
      try self.insertTask(db, "t-ai", "Weekly review", "open", priority: 2)
      try db.execute(
        sql: "UPDATE tasks SET ai_notes = '项目进度 AI 备注' WHERE id = 't-ai'")
      try self.insertTask(db, "t-body", "Shopping list", "open", priority: 2)
      try db.execute(
        sql: "UPDATE tasks SET body = '周末讨论项目进度' WHERE id = 't-body'")
      try self.insertTask(db, "t-title", "项目进度", "open", priority: 2)
      return try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("项目进度"), page: .default)
    }
    XCTAssertEqual(result.rows.count, 3)
    XCTAssertEqual(result.rows[0].core.id, "t-title")
    XCTAssertEqual(result.rows[1].core.id, "t-body")
    XCTAssertEqual(result.rows[2].core.id, "t-ai")
  }

  func testTrigramUpdateTriggerReindexesOnTitleChange() throws {
    let store = try TestSupport.freshStore()
    try store.writer.write { db in
      try self.insertTask(db, "t1", "周末买苹果", "open", priority: 2)
    }
    try store.writer.write { db in
      let before = try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("买苹果"), page: .default)
      XCTAssertEqual(before.rows.count, 1)

      try db.execute(sql: "UPDATE tasks SET title = '周末买香蕉' WHERE id = 't1'")

      let oldAfter = try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("买苹果"), page: .default)
      XCTAssertEqual(oldAfter.rows.count, 0)

      let newAfter = try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("买香蕉"), page: .default)
      XCTAssertEqual(newAfter.rows.count, 1)
    }
  }

  /// Functional half of the Rust `search_trigram_handles_5000_cjk_tasks_quickly`
  /// perf test: the wall-clock assertion is intentionally dropped (Swift/GRDB
  /// timing characteristics differ from rusqlite). This pins that a unique CJK
  /// substring is found among 5000 trigram-indexed rows.
  func testSearchTrigramFindsUniqueMatchAmong5000CjkTasks() throws {
    let store = try TestSupport.freshStore()
    let result = try store.writer.write { db -> TaskRepo.Search.Result in
      try self.insertList(db, "bench-list", "Bench")
      let pool = Array("任务项目计划想法笔记会议日程提醒目标工作学习练习阅读整理")
      for i in 0..<5000 {
        let base = i % pool.count
        let title = String((0..<6).map { pool[(base + $0) % pool.count] })
        let id = String(format: "bench-%05d", i)
        try db.execute(
          sql: """
            INSERT INTO tasks (id, title, status, list_id, version, created_at, updated_at, defer_count) \
            VALUES (?1, ?2, 'open', 'bench-list', '0000000000000_0000_0000000000000000', \
                    '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z', 0)
            """,
          arguments: [id, title])
      }
      try db.execute(
        sql: "UPDATE tasks SET title = '独特查询标记' WHERE id = 'bench-02500'")
      return try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("独特查询"), page: .default)
    }
    XCTAssertEqual(result.totalMatching, 1)
    XCTAssertEqual(result.rows[0].core.id, "bench-02500")
  }

  // ── Folded scan ────────────────────────────────────────

  /// The titles among `titles` (each an open task) that the production search
  /// returns for `query`, in result order.
  private func titlesFound(by query: String, among titles: [String]) throws -> [String] {
    let store = try TestSupport.freshStore()
    return try store.writer.write { db -> [String] in
      for (index, title) in titles.enumerated() {
        try self.insertTask(db, "t\(index)", title, "open", priority: 2)
      }
      let result = try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred(query), page: .default)
      XCTAssertEqual(result.totalMatching, Int64(result.rows.count), "query \(query)")
      return result.rows.map(\.core.title)
    }
  }

  /// Each row is a stored title and the queries a person would type for it:
  /// the index leaves these apart (ё against е, ł against l, đ against d, and
  /// so on) and the folded scan joins them.
  func testFoldedScanFindsTitlesTypedWithOtherLettersOrCase() throws {
    let cases: [(title: String, queries: [String])] = [
      ("Всё ещё впереди", ["все еще", "ВСЁ", "все"]),
      ("Ёлку купить", ["елку", "ёлку", "ЕЛКУ"]),
      ("Łódź: kupić mleko", ["lodz", "łódź", "LODZ kupic"]),
      ("Đi chợ mua rau", ["di cho", "ĐI", "DI CHO MUA"]),
      ("Straße putzen", ["strasse", "STRASSE", "Straße"]),
      ("Işık faturasını öde", ["ışık", "isik", "ISIK", "Işık"]),
      ("İstanbul gezisi", ["istanbul", "İSTANBUL", "ıstanbul"]),
      ("Καλημέρα κόσμε", ["καλημερα", "ΚΑΛΗΜΕΡΑ", "κοσμε"]),
      ("λόγος και πράξη", ["λογοσ", "ΛΟΓΟΣ", "λογος"]),
      ("أسماء الطلاب", ["اسماء", "الطلاب", "أسماء"]),
      ("کتاب خوب", ["كتاب", "کتاب", "كتاب خوب"]),
      ("Ærlig Øl bestilt", ["aerlig", "ol bestilt"]),
      ("שָׁלוֹם עולם", ["שלום", "עולם"]),
    ]
    for (title, queries) in cases {
      for query in queries {
        XCTAssertEqual(
          try titlesFound(by: query, among: [title, "Unrelated chore", "Другое дело"]), [title],
          "\(query) should find \(title)")
      }
    }
  }

  func testFoldedScanRequiresEveryWordAndFindsNothingElse() throws {
    let titles = ["Купить молоко и хлеб", "Купить билеты", "Позвонить маме"]
    XCTAssertEqual(try titlesFound(by: "купить хлеб", among: titles), [titles[0]])
    XCTAssertEqual(
      try titlesFound(by: "КУПИТЬ", among: titles).sorted(), [titles[0], titles[1]].sorted())
    XCTAssertEqual(try titlesFound(by: "купить сахар", among: titles), [])
    XCTAssertEqual(try titlesFound(by: "çhezzz", among: titles), [])
  }

  /// Punctuation in the query only separates words, so LIKE wildcards typed
  /// by the user never act as wildcards.
  func testFoldedScanTreatsLikeWildcardsAsText() throws {
    let titles = ["Łódź 100% done", "Łódź a_b"]
    XCTAssertEqual(try titlesFound(by: "lodz 100%", among: titles), [titles[0]])
    XCTAssertEqual(try titlesFound(by: "lodz a_b", among: titles), [titles[1]])
    XCTAssertEqual(try titlesFound(by: "lodz %", among: titles).sorted(), titles.sorted())
  }

  func testFoldedScanMatchesTagNames() throws {
    let store = try TestSupport.freshStore()
    let found = try store.writer.write { db -> [String] in
      try self.insertTask(db, "t1", "Weekly report", "open", priority: 2)
      try self.insertTask(db, "t2", "Another report", "open", priority: 2)
      try db.execute(
        sql: """
          INSERT INTO tags (id, display_name, lookup_key, version, created_at, updated_at) \
          VALUES ('tag-1', 'Ёжик', 'ёжик', \
          '0000000000000_0000_0000000000000000', '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z')
          """)
      try db.execute(
        sql: """
          INSERT INTO task_tags (task_id, tag_id, version, created_at) \
          VALUES ('t1', 'tag-1', '0000000000000_0000_0000000000000000', '2026-01-01T00:00:00Z')
          """)
      return try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("ежик"), page: .default
      ).rows.map(\.core.id)
    }
    XCTAssertEqual(found, ["t1"])
  }

  func testFoldedScanHonorsStatusFilterOrderingAndArchive() throws {
    let store = try TestSupport.freshStore()
    try store.writer.write { db in
      try self.insertTask(db, "done", "Łódź trip report", "completed", priority: 1)
      try self.insertTask(db, "later", "Łódź", "someday", priority: 1)
      try self.insertTask(db, "open-exact", "Łódź", "open", priority: 3)
      try self.insertTask(db, "open-long", "Łódź weekend trip planning", "open", priority: 1)
      try self.insertTask(db, "gone", "Łódź archived", "open", priority: 1)
      try db.execute(
        sql: "UPDATE tasks SET archived_at = '2026-01-02T00:00:00.000Z' WHERE id = 'gone'")

      let all = try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("lodz"), page: .default)
      // Open tasks first (an exact title match above a longer title), then
      // someday, then completed; the archived task is never returned.
      XCTAssertEqual(all.rows.map(\.core.id), ["open-exact", "open-long", "later", "done"])
      XCTAssertEqual(all.totalMatching, 4)

      let open = try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("lodz", status: ["open"]), page: .default)
      XCTAssertEqual(open.rows.map(\.core.id), ["open-exact", "open-long"])

      let second = try TaskRepo.Search.searchTasksWithFallback(
        db, predicate: self.pred("lodz"), page: Pagination(limit: 2, offset: 2))
      XCTAssertEqual(second.rows.map(\.core.id), ["later", "done"])
      XCTAssertEqual(second.totalMatching, 4)
    }
  }

  /// An index hit is returned as before; the folded scan does not widen it.
  func testFoldedScanDoesNotRunWhenTheIndexFoundSomething() throws {
    let titles = ["Łódź trip", "lodz notes"]
    XCTAssertEqual(try titlesFound(by: "lodz", among: titles), ["lodz notes"])
  }

  /// Body text and AI notes are folded too, and a word may sit in a different
  /// field than the others.
  func testFoldedScanReadsBodiesAndNotes() throws {
    let store = try TestSupport.freshStore()
    try store.writer.write { db in
      try self.insertTask(db, "body", "План", "open", priority: 2)
      try db.execute(sql: "UPDATE tasks SET body = 'Ёлка во дворе' WHERE id = 'body'")
      try self.insertTask(db, "notes", "Заметка", "open", priority: 2)
      try db.execute(sql: "UPDATE tasks SET ai_notes = 'Всё ещё актуально' WHERE id = 'notes'")
      try self.insertTask(db, "none", "Другое", "open", priority: 2)

      func found(_ query: String) throws -> [String] {
        try TaskRepo.Search.searchTasksWithFallback(
          db, predicate: self.pred(query), page: .default
        ).rows.map(\.core.id)
      }
      XCTAssertEqual(try found("елка"), ["body"])
      XCTAssertEqual(try found("все еще"), ["notes"])
      XCTAssertEqual(try found("заметка все"), ["notes"])
      XCTAssertEqual(try found("елка заметка"), [])
    }
  }

  /// The short trailing token is retried alone through LIKE only after the
  /// folded scan, which requires every word, found nothing.
  func testShortTrailingTokenRetryRunsAfterTheFoldedScan() throws {
    let titles = ["Unrelated chore", "Đi chợ mua rau"]
    XCTAssertEqual(try titlesFound(by: "di cho", among: titles), [titles[1]])
    XCTAssertEqual(try titlesFound(by: "zzz cho", among: titles), [titles[0]])
  }

  // ── Scripts without word spaces beyond CJK ───────────────────

  func testThaiQueryFindsAWordInsideAnUnspacedTitle() throws {
    let titles = ["ที่ต้องทำวันนี้ซื้อของ", "ประชุมทีมพรุ่งนี้", "Unrelated"]
    XCTAssertEqual(try titlesFound(by: "วันนี้", among: titles), [titles[0]])
    XCTAssertEqual(try titlesFound(by: "ซื้อของ", among: titles), [titles[0]])
    XCTAssertEqual(try titlesFound(by: "ทีม", among: titles), [titles[1]])
    XCTAssertEqual(try titlesFound(by: "ทีมพรุ่ง", among: titles), [titles[1]])
    XCTAssertEqual(try titlesFound(by: "ไม่มี", among: titles), [])
  }

  func testKhmerAndBurmeseQueriesFindWordsInsideTitles() throws {
    XCTAssertEqual(
      try titlesFound(by: "អីវ៉ាន់", among: ["ទិញអីវ៉ាន់នៅផ្សារ", "Unrelated"]),
      ["ទិញអីវ៉ាន់នៅផ្សារ"])
    XCTAssertEqual(
      try titlesFound(by: "ဈေးဝယ်", among: ["မနက်ဖြန်ဈေးဝယ်ရန်", "Unrelated"]),
      ["မနက်ဖြန်ဈေးဝယ်ရန်"])
  }

  // ── is_fts_schema_missing classifier (fts_schema.rs) ─────────

  func testIsFtsSchemaMissingMatchesLiveSqliteMissingTableText() throws {
    let queue = try DatabaseQueue()
    try queue.read { db in
      do {
        _ = try Row.fetchAll(
          db, sql: "SELECT rowid FROM tasks_fts WHERE tasks_fts MATCH 'x'")
        XCTFail("expected missing-table error")
      } catch {
        XCTAssertTrue(
          TaskRepo.Search.isFtsSchemaMissing(error),
          "SQLite wording for missing-table drifted: \(error)")
      }
    }
  }

  func testIsFtsSchemaMissingRejectsRealErrors() throws {
    let queue = try DatabaseQueue()
    try queue.write { db in
      try db.execute(sql: "CREATE TABLE t (id INTEGER PRIMARY KEY, title TEXT)")
      do {
        _ = try Row.fetchAll(db, sql: "SELECT no_such_column FROM t")
        XCTFail("expected bad-column error")
      } catch {
        XCTAssertFalse(
          TaskRepo.Search.isFtsSchemaMissing(error),
          "generic SQL error should not be classified as schema-missing: \(error)")
      }
    }
  }
}
