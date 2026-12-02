BEGIN;
SET LOCAL ROLE whose_row_owner;
SET LOCAL whose_row.user_id = 'sam';

DO $$
DECLARE
    visible_notes bigint;
BEGIN
    SELECT count(*) INTO visible_notes FROM whose_row.notes;
    IF visible_notes <> 2 THEN
        RAISE EXCEPTION 'The table owner should see both seed notes, saw %', visible_notes;
    END IF;
    RAISE NOTICE 'PASS table owner with Sam''s identity: % notes', visible_notes;
END;
$$;

ALTER TABLE whose_row.notes FORCE ROW LEVEL SECURITY;

DO $$
BEGIN
    -- All notes policies apply to whose_row_runtime. The owner gets default deny.
    IF EXISTS (SELECT FROM whose_row.notes) THEN
        RAISE EXCEPTION 'The table owner could read notes under FORCE ROW LEVEL SECURITY';
    END IF;
    RAISE NOTICE 'PASS table owner with FORCE ROW LEVEL SECURITY: 0 notes';
END;
$$;

ROLLBACK;
