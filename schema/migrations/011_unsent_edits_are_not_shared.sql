-- 009 filled sync_shared_records from the rows on this device. A row with an edit
-- that was never sent holds something iCloud does not, and comparing with it
-- takes the edit for a state both devices started from, so a change made
-- elsewhere to another field would undo the edit. Without a shared record the
-- newer version decides the whole row once.
DELETE FROM sync_shared_records
 WHERE EXISTS (
     SELECT 1 FROM sync_outbox
      WHERE sync_outbox.entity_type = sync_shared_records.entity_type
        AND sync_outbox.entity_id = sync_shared_records.entity_id
        AND sync_outbox.synced_at IS NULL
 );
