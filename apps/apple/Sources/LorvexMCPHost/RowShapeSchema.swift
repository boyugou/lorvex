import MCP

/// The arguments that choose what a row carries, the same in every tool that
/// returns a list of tasks or a list of events.
enum RowShapeSchema {
  static let task = properties(
    fields: TaskValueOptions.fieldNames, include: TaskValueOptions.includeValues,
    fieldsNote: "Return only these fields, and id. list_id brings list_name.")

  static let event = properties(
    fields: CalendarEventValueOptions.fieldNames, include: CalendarEventValueOptions.includeValues,
    fieldsNote:
      "Return only these fields, id and event_id. A recurring canonical row adds its recurrence address, and a clock its timezone."
  )

  private static func properties(
    fields: [String], include: [String], fieldsNote: String
  ) -> [String: Value] {
    func names(_ values: [String], _ description: String) -> Value {
      .object([
        "type": .string("array"),
        "items": .object(["type": .string("string"), "enum": .array(values.map(Value.string))]),
        "description": .string(description),
      ])
    }
    return [
      "shape": .object([
        "type": .string("string"),
        "enum": .array([.string("compact"), .string("full")]),
        "description": .string(
          "compact (default) leaves out empty and rarely needed fields; full returns every field."),
      ]),
      "include_nulls": .object([
        "type": .string("boolean"),
        "description": .string("Include explicit null values. Defaults to false for compact and true for full."),
      ]),
      "fields": names(fields, fieldsNote),
      "include": names(include, "Fields or groups of fields to add to compact rows."),
    ]
  }
}

/// Sentences every tool that returns event rows shares.
enum CalendarEventRowCopy {
  static let identity =
    " id identifies the row; event_id is its source's stable address. Pass a canonical one to the event tools, or a provider one as provider_event_id with provider_source to the provider-link tools."

  static let cache =
    " eventkit_cache says which days of the Apple calendars this device has read; treat the others as unknown. With status unavailable, reason says why: not_shared (the user turned off sharing them), not_connected (Lorvex has no access to them here) or read_failed."
}
