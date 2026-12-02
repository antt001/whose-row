BEGIN;

DO $$
BEGIN
    IF current_user <> 'whose_row_runtime' OR session_user <> 'whose_row_runtime' THEN
        RAISE EXCEPTION 'Verification requires a runtime session';
    END IF;
    IF EXISTS (SELECT FROM whose_row.notes) THEN
        RAISE EXCEPTION 'A request without an identity could read notes';
    END IF;
    RAISE NOTICE 'PASS missing identity: 0 notes';
END;
$$;

SET LOCAL whose_row.user_id = 'mira';

DO $$
DECLARE
    visible_notes text[];
    changed integer;
BEGIN
    SELECT array_agg(body ORDER BY id) INTO visible_notes FROM whose_row.notes;
    IF visible_notes IS DISTINCT FROM ARRAY['Harbor launch checklist'] THEN
        RAISE EXCEPTION 'Mira saw unexpected notes: %', visible_notes;
    END IF;
    RAISE NOTICE 'PASS viewer read without a workspace filter: %', visible_notes[1];

    IF EXISTS (SELECT FROM whose_row.notes WHERE workspace_id = 2) THEN
        RAISE EXCEPTION 'Mira could read Orchard notes';
    END IF;
    RAISE NOTICE 'PASS cross-workspace read: 0 notes';

    UPDATE whose_row.notes SET body = 'Viewer update' WHERE workspace_id = 1;
    GET DIAGNOSTICS changed = ROW_COUNT;
    IF changed <> 0 THEN
        RAISE EXCEPTION 'Mira updated % notes', changed;
    END IF;
    RAISE NOTICE 'PASS viewer update: UPDATE %', changed;

    BEGIN
        INSERT INTO whose_row.notes (workspace_id, body) VALUES (1, 'Viewer insert');
        RAISE EXCEPTION 'Mira inserted a note';
    EXCEPTION WHEN insufficient_privilege THEN
        IF SQLERRM NOT LIKE 'new row violates row-level security policy%' THEN
            RAISE;
        END IF;
        RAISE NOTICE 'PASS viewer insert: % [%]', SQLERRM, SQLSTATE;
    END;
END;
$$;

SET LOCAL whose_row.user_id = 'eli';

DO $$
DECLARE
    note_id integer;
    updated_body text;
    changed integer;
BEGIN
    INSERT INTO whose_row.notes (workspace_id, body) VALUES (1, 'New Harbor note')
        RETURNING id INTO STRICT note_id;
    UPDATE whose_row.notes SET body = 'Edited Harbor note' WHERE id = note_id
        RETURNING body INTO STRICT updated_body;
    IF updated_body IS DISTINCT FROM 'Edited Harbor note' THEN
        RAISE EXCEPTION 'Unexpected body after update: %', updated_body;
    END IF;
    RAISE NOTICE 'PASS editor insert and update: %', updated_body;

    UPDATE whose_row.notes SET body = 'Cross-workspace update' WHERE workspace_id = 2;
    GET DIAGNOSTICS changed = ROW_COUNT;
    IF changed <> 0 THEN
        RAISE EXCEPTION 'Eli updated % Orchard notes', changed;
    END IF;
    RAISE NOTICE 'PASS cross-workspace update: UPDATE %', changed;

    BEGIN
        INSERT INTO whose_row.notes (workspace_id, body) VALUES (2, 'Cross-workspace insert');
        RAISE EXCEPTION 'Eli inserted an Orchard note';
    EXCEPTION WHEN insufficient_privilege THEN
        IF SQLERRM NOT LIKE 'new row violates row-level security policy%' THEN
            RAISE;
        END IF;
        RAISE NOTICE 'PASS cross-workspace insert: % [%]', SQLERRM, SQLSTATE;
    END;

    BEGIN
        INSERT INTO whose_row.memberships (workspace_id, user_id, access)
            VALUES (2, 'eli', 'editor');
        RAISE EXCEPTION 'The runtime role inserted a membership';
    EXCEPTION WHEN insufficient_privilege THEN
        IF SQLERRM <> 'permission denied for table memberships' THEN
            RAISE;
        END IF;
        RAISE NOTICE 'PASS runtime membership insert: % [%]', SQLERRM, SQLSTATE;
    END;

    BEGIN
        UPDATE whose_row.memberships SET access = 'editor'
            WHERE workspace_id = 1 AND user_id = 'mira';
        RAISE EXCEPTION 'The runtime role updated memberships';
    EXCEPTION WHEN insufficient_privilege THEN
        IF SQLERRM <> 'permission denied for table memberships' THEN
            RAISE;
        END IF;
        RAISE NOTICE 'PASS runtime membership update: % [%]', SQLERRM, SQLSTATE;
    END;

    BEGIN
        DELETE FROM whose_row.memberships WHERE workspace_id = 1 AND user_id = 'mira';
        RAISE EXCEPTION 'The runtime role deleted memberships';
    EXCEPTION WHEN insufficient_privilege THEN
        IF SQLERRM <> 'permission denied for table memberships' THEN
            RAISE;
        END IF;
        RAISE NOTICE 'PASS runtime membership delete: % [%]', SQLERRM, SQLSTATE;
    END;
END;
$$;

SET LOCAL whose_row.user_id = 'noa';

DO $$
BEGIN
    IF (SELECT count(DISTINCT workspace_id) FROM whose_row.notes) <> 2 THEN
        RAISE EXCEPTION 'Noa should see notes in both workspaces';
    END IF;

    BEGIN
        -- Noa is an editor in both workspaces, so the column grant is decisive.
        UPDATE whose_row.notes SET workspace_id = 2 WHERE workspace_id = 1;
        RAISE EXCEPTION 'Noa was allowed to change a note''s workspace';
    EXCEPTION WHEN insufficient_privilege THEN
        IF SQLERRM <> 'permission denied for table notes' THEN
            RAISE;
        END IF;
        RAISE NOTICE 'PASS workspace ID change: % [%]', SQLERRM, SQLSTATE;
    END;

    BEGIN
        DELETE FROM whose_row.notes WHERE workspace_id = 1;
        RAISE EXCEPTION 'Noa was allowed to delete notes';
    EXCEPTION WHEN insufficient_privilege THEN
        IF SQLERRM <> 'permission denied for table notes' THEN
            RAISE;
        END IF;
        RAISE NOTICE 'PASS runtime note delete: % [%]', SQLERRM, SQLSTATE;
    END;
END;
$$;

SET LOCAL whose_row.user_id = 'sam';

DO $$
BEGIN
    IF EXISTS (SELECT FROM whose_row.notes) THEN
        RAISE EXCEPTION 'Sam could read notes without a membership';
    END IF;
    RAISE NOTICE 'PASS user without membership: 0 notes';
END;
$$;

ROLLBACK;

-- Reuse this session for two transactions, as a connection pool would.
BEGIN;

DO $$
DECLARE
    visible_notes text[];
BEGIN
    PERFORM set_config('whose_row.user_id', 'mira', true);
    SELECT array_agg(body ORDER BY id) INTO visible_notes FROM whose_row.notes;
    IF visible_notes IS DISTINCT FROM ARRAY['Harbor launch checklist'] THEN
        RAISE EXCEPTION 'The request using set_config saw unexpected notes: %', visible_notes;
    END IF;
    RAISE NOTICE 'PASS set_config identity: %', visible_notes[1];
END;
$$;

COMMIT;

BEGIN;

DO $$
BEGIN
    IF NULLIF(current_setting('whose_row.user_id', true), '') IS NOT NULL THEN
        RAISE EXCEPTION 'The request identity survived commit';
    END IF;
    IF EXISTS (SELECT FROM whose_row.notes) THEN
        RAISE EXCEPTION 'The next request could read notes without setting an identity';
    END IF;
    RAISE NOTICE 'PASS transaction-local identity after commit: 0 notes';
END;
$$;

COMMIT;
