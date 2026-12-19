import MCP

extension ReviewToolCatalog {
  static let weeklyReviewBriefTool = Tool(
    name: "get_weekly_brief",
    title: "Get Weekly Brief",
    description:
      "Read a pre-populated weekly review brief of the week that just ended. Use at the start of a weekly review session to orient the assistant before engaging the user. It looks back only: for the days ahead, read get_upcoming_tasks and get_calendar_timeline. Each list section is bounded by its limit parameter. Returns {window {label, days}, completed_this_week, stalled_lists (active lists with open tasks, none of them updated in the window), frequently_deferred (unfinished tasks deferred three or more times), overdue_count (unfinished tasks whose due_date has passed, wherever they are planned), someday_items, created_this_week, estimate_summary, section_meta} where section_meta carries per-section limit/total_matching/returned/truncated counts.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "completed_limit": .object([
          "type": .string("integer"),
          "description": .string("Maximum completed tasks to return"),
        ]),
        "stalled_lists_limit": .object([
          "type": .string("integer"),
          "description": .string("Maximum stalled lists to return"),
        ]),
        "deferred_limit": .object([
          "type": .string("integer"),
          "description": .string("Maximum frequently deferred tasks to return"),
        ]),
        "someday_limit": .object([
          "type": .string("integer"),
          "description": .string("Maximum someday tasks to return"),
        ]),
      ]),
    ]),
    annotations: .init(readOnlyHint: true, openWorldHint: false)
  )

  static let reviewHistoryTool = Tool(
    name: "get_review_history",
    title: "Get Review History",
    description:
      "Return daily review entries across a date window, newest first. Use to look at what the user wrote in past daily reviews, or to check whether a review was already created for a specific day. Returns daily review objects, newest first, with date, summary, wins, blockers, learnings, and linked task/list ids. There is no offset: narrow from and to to reach older reviews.",
    inputSchema: .object([
      "type": .string("object"),
      "properties": .object([
        "from": .object([
          "type": .string("string"),
          "description": .string("Earliest date (YYYY-MM-DD, inclusive)."),
        ]),
        "to": .object([
          "type": .string("string"),
          "description": .string("Latest date (YYYY-MM-DD, inclusive)."),
        ]),
        "limit": .object([
          "type": .string("integer"),
          "description": .string("Maximum number of reviews to return. Defaults to 30."),
        ]),
      ]),
    ]),
    annotations: .init(readOnlyHint: true, openWorldHint: false)
  )

}
