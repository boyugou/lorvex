-- The fields iCloud was last known to hold for the records that carry one
-- version for all their fields. An unsent local edit and a received record are
-- both compared with them, so two devices that changed different fields keep
-- both changes. Device-local: never exported or synchronized.
CREATE TABLE sync_shared_records (
    entity_type TEXT NOT NULL CHECK (
        entity_type IN (
            'list', 'habit', 'tag', 'task_checklist_item', 'daily_review', 'habit_completion'
        )
    ),
    entity_id   TEXT NOT NULL,
    version     TEXT NOT NULL CHECK (
        length(version) = 35 AND substr(version, 14, 1) = '_' AND substr(version, 19, 1) = '_'
        AND substr(version, 1, 13) <= '9999913599999'
        AND substr(version, 1, 13) NOT GLOB '*[^0-9]*'
        AND substr(version, 15, 4) NOT GLOB '*[^0-9]*'
        AND substr(version, 20, 16) NOT GLOB '*[^0-9a-f]*'
    ),
    payload     TEXT NOT NULL CHECK (json_valid(payload)),
    PRIMARY KEY (entity_type, entity_id)
) STRICT;

-- Rows that exist before this table does. A row whose latest edit has not been
-- sent yet starts from that edit, which leaves it to the newer version once.
INSERT INTO sync_shared_records (entity_type, entity_id, version, payload)
SELECT 'list', id, version, json_object(
    'name', name, 'description', description, 'ai_notes', ai_notes, 'color', color,
    'icon', icon, 'archived_at', archived_at, 'position', position)
  FROM lists;

INSERT INTO sync_shared_records (entity_type, entity_id, version, payload)
SELECT 'habit', id, version, json_object(
    'name', name, 'icon', icon, 'color', color, 'cue', cue,
    'frequency_type', frequency_type,
    'weekdays', json((
        SELECT json_group_array(weekday)
          FROM (SELECT weekday FROM habit_weekdays WHERE habit_id = habits.id ORDER BY weekday)
    )),
    'per_period_target', per_period_target, 'day_of_month', day_of_month,
    'target_count', target_count, 'milestone_target', milestone_target,
    'archived', json(CASE archived WHEN 0 THEN 'false' ELSE 'true' END),
    'position', position)
  FROM habits;

INSERT INTO sync_shared_records (entity_type, entity_id, version, payload)
SELECT 'tag', id, version, json_object('display_name', display_name, 'color', color)
  FROM tags;

INSERT INTO sync_shared_records (entity_type, entity_id, version, payload)
SELECT 'task_checklist_item', id, version, json_object(
    'text', text, 'position', position, 'completed_at', completed_at)
  FROM task_checklist_items;

INSERT INTO sync_shared_records (entity_type, entity_id, version, payload)
SELECT 'daily_review', date, version, json_object(
    'summary', summary, 'mood', mood, 'energy_level', energy_level, 'wins', wins,
    'blockers', blockers, 'learnings', learnings,
    'linked_task_ids', json((
        SELECT json_group_array(task_id)
          FROM (SELECT task_id FROM daily_review_task_links
                 WHERE review_date = daily_reviews.date ORDER BY task_id)
    )),
    'linked_list_ids', json((
        SELECT json_group_array(list_id)
          FROM (SELECT list_id FROM daily_review_list_links
                 WHERE review_date = daily_reviews.date ORDER BY list_id)
    )))
  FROM daily_reviews;

INSERT INTO sync_shared_records (entity_type, entity_id, version, payload)
SELECT 'habit_completion', habit_id || ':' || completed_date, version,
       json_object('value', value, 'note', note)
  FROM habit_completions;
