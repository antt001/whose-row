BEGIN;

DO $$
DECLARE
    membership_access text;
    changed integer;
BEGIN
    IF current_user <> 'whose_row_membership_admin'
       OR session_user <> 'whose_row_membership_admin' THEN
        RAISE EXCEPTION 'Verification requires a membership admin session';
    END IF;

    INSERT INTO whose_row.memberships (workspace_id, user_id, access)
        VALUES (2, 'sam', 'viewer');
    UPDATE whose_row.memberships SET access = 'editor'
        WHERE workspace_id = 2 AND user_id = 'sam';
    SELECT access INTO STRICT membership_access FROM whose_row.memberships
        WHERE workspace_id = 2 AND user_id = 'sam';
    IF membership_access IS DISTINCT FROM 'editor' THEN
        RAISE EXCEPTION 'The membership admin could not change access';
    END IF;
    DELETE FROM whose_row.memberships WHERE workspace_id = 2 AND user_id = 'sam';
    GET DIAGNOSTICS changed = ROW_COUNT;
    IF changed <> 1 THEN
        RAISE EXCEPTION 'The membership admin removed % memberships', changed;
    END IF;
    RAISE NOTICE 'PASS membership admin can add, change, and remove a membership';
END;
$$;

ROLLBACK;
