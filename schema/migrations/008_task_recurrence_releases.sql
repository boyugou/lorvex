-- Preserve explicit predecessor releases across later task edits and sync.
ALTER TABLE tasks ADD COLUMN recurrence_release_versions TEXT
  CHECK (recurrence_release_versions IS NULL OR json_valid(recurrence_release_versions));
