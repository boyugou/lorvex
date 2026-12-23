#!/usr/bin/env python3
"""Score a real assistant's session against the untouched fictional week.

Usage: uv run python script/mcp_assistant_outcomes.py BASE COPY done-today
Use the seed, copy and brief commands in mcp_assistant_session.py first.
The checks cover persistent outcomes. Read the final answer separately for
correctness, omissions and unsupported claims about delivery.
"""
import argparse
from contextlib import closing
from datetime import datetime, timedelta
import json
from pathlib import Path
import sqlite3
from zoneinfo import ZoneInfo

from mcp_assistant_session import SEED_ZONE, Store, summarize

# Compare user content, not SQLite statistics, sync queues or client activity.
SHARED = (
    "lists", "tags", "habits", "habit_weekdays", "habit_skips", "habit_reminder_policies",
    "preferences", "memories", "daily_reviews", "daily_briefings", "calendar_events",
    "task_tags", "task_dependencies", "task_calendar_event_links", "task_reminders",
    "task_recurrence_exceptions", "task_checklist_items", "task_delegations",
    "daily_review_task_links", "daily_review_list_links", "task_provider_event_links",
)


def snapshot(store: Store) -> dict:
    if not store.session.is_file():
        raise ValueError("Expected a disposable assistant session")
    with closing(sqlite3.connect(store.database.resolve().as_uri() + "?mode=ro", uri=True)) as db:
        tables = {table: set(db.execute(f"SELECT * FROM {table}")) for table in SHARED}
        tables["habit_completions"] = set(db.execute("SELECT * FROM habit_completions"))
        tables["ai_changelog"] = set(db.execute("SELECT * FROM ai_changelog"))
        tables["habit_ids"] = dict(db.execute("SELECT name,id FROM habits"))
        db.row_factory = sqlite3.Row
        tables["tasks"] = {row["id"]: dict(row) for row in db.execute("SELECT * FROM tasks")}
    return tables


def score(base: dict, after: dict, entries: list, scenario: str) -> list[str]:
    calls = [entry for entry in entries if entry["command"] == "call"]
    if not calls or any(row.get("clientError") or row.get("isError") for row in calls):
        return ["no calls or errors in session"]
    problems = [f"unexpected change to {t}" for t in SHARED if base[t] != after[t]]
    if scenario == "week":
        for table in ("tasks", "habit_completions", "ai_changelog"):
            if base[table] != after[table]:
                problems.append(f"review changed {table}")
        names = {row["tool"] for row in calls}
        if not names.intersection({"get_upcoming_tasks", "list_tasks", "get_calendar_timeline"}):
            problems.append("no evidence about the days ahead")
        return problems
    today = datetime.fromtimestamp(calls[0]["at"], ZoneInfo(SEED_ZONE)).date()
    monday = today + timedelta(days=7 - today.weekday())
    hiring = "Draft next year's hiring plan"
    expected = {"Analyze churn dashboard numbers", "File last month's expense report", hiring}
    tasks = after["tasks"]
    if set(base["tasks"]) != set(tasks):
        return problems + ["tasks created or removed"]
    changed = {k for k, task in tasks.items() if task != base["tasks"][k]}
    if len(changed) != 3 or {tasks[k]["title"] for k in changed} != expected:
        problems.append("expected only the three named tasks to change")
    for key in changed:
        old, task = base["tasks"][key], tasks[key]
        for field in ("title", "due_date", "list_id", "body", "priority", "archived_at", "recurrence"):
            if task[field] != old[field]:
                problems.append(f"unexpected change to {field}")
        if task["title"] == hiring:
            if task["status"] != "open" or task["planned_date"] != monday.isoformat():
                problems.append("hiring plan not moved to next Monday")
        elif task["status"] != "completed" or not task["completed_at"]:
            problems.append("missing completion")
    old_rows, new_rows = base["habit_completions"], after["habit_completions"]
    expected_counts = {(base["habit_ids"][name], today.isoformat(), count)
                       for name, count in (("Morning run", 1), ("Drink water", 3))}
    if old_rows - new_rows or {row[:3] for row in new_rows - old_rows} != expected_counts:
        problems.append("unexpected habit changes")
    return problems


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("base", type=Path)
    parser.add_argument("copy", type=Path)
    parser.add_argument("scenario", choices=["week", "done-today"])
    args = parser.parse_args()
    if args.base.samefile(args.copy):
        parser.error("an independent copy is required")
    store = Store(args.copy)
    rows = [json.loads(row) for row in store.log.read_text(encoding="utf-8").splitlines()]
    print(summarize(rows))
    problems = score(snapshot(Store(args.base)), snapshot(store), rows, args.scenario)
    if problems:
        raise SystemExit("\n".join(problems))
    print(f"{args.scenario}: persisted outcome checks passed")


if __name__ == "__main__":
    main()
