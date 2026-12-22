-- Whether an event of the system calendar leaves its time open: its calendar
-- marks it free, it was canceled, or the person declined it. Set by the next
-- refresh. Device-local provider data only: no sync payload change.
ALTER TABLE provider_calendar_events ADD COLUMN leaves_time_free INTEGER NOT NULL DEFAULT 0
    CHECK (leaves_time_free IN (0, 1));
