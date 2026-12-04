-- A portable restore may stop between creating a task and attaching fields
-- that depend on the rest of the backup. Keep a local receipt until that
-- deferred writes finish. The receipt is neither exported nor synchronized.
CREATE TABLE local_task_restore_progress (
    task_id          TEXT PRIMARY KEY NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
    record_digest    BLOB NOT NULL CHECK (length(record_digest) = 32),
    task_row_version  TEXT NOT NULL CHECK (
        length(task_row_version) = 35 AND substr(task_row_version, 14, 1) = '_'
        AND substr(task_row_version, 19, 1) = '_'
        AND substr(task_row_version, 1, 13) <= '9999913599999'
        AND substr(task_row_version, 1, 13) NOT GLOB '*[^0-9]*'
        AND substr(task_row_version, 15, 4) NOT GLOB '*[^0-9]*'
        AND substr(task_row_version, 20, 16) NOT GLOB '*[^0-9a-f]*'
    ),
    remaining_steps  INTEGER NOT NULL CHECK (remaining_steps BETWEEN 1 AND 7)
) STRICT;

-- A sync merge can change a task without advancing its overall row version.
-- Dependency edges can also change independently of their parent task.
CREATE TRIGGER local_task_restore_progress_task_edited
AFTER UPDATE ON tasks
BEGIN
    DELETE FROM local_task_restore_progress WHERE task_id = OLD.id;
END;

CREATE TRIGGER local_task_restore_progress_dependency_added
AFTER INSERT ON task_dependencies
BEGIN
    DELETE FROM local_task_restore_progress WHERE task_id = NEW.task_id;
END;

CREATE TRIGGER local_task_restore_progress_dependency_removed
AFTER DELETE ON task_dependencies
BEGIN
    DELETE FROM local_task_restore_progress WHERE task_id = OLD.task_id;
END;

CREATE TRIGGER local_task_restore_progress_dependency_moved
AFTER UPDATE OF task_id, depends_on_task_id ON task_dependencies
WHEN OLD.task_id != NEW.task_id OR OLD.depends_on_task_id != NEW.depends_on_task_id
BEGIN
    DELETE FROM local_task_restore_progress WHERE task_id IN (OLD.task_id, NEW.task_id);
END;
