BEGIN;

CREATE ROLE whose_row_owner NOLOGIN NOSUPERUSER NOBYPASSRLS;
CREATE ROLE whose_row_runtime LOGIN NOSUPERUSER NOBYPASSRLS;
CREATE ROLE whose_row_membership_admin LOGIN NOSUPERUSER NOBYPASSRLS;

CREATE SCHEMA whose_row AUTHORIZATION whose_row_owner;
SET LOCAL ROLE whose_row_owner;

CREATE TABLE whose_row.workspaces (
    id integer PRIMARY KEY,
    name text NOT NULL
);

CREATE TABLE whose_row.users (
    id text PRIMARY KEY,
    name text NOT NULL
);

CREATE TABLE whose_row.memberships (
    workspace_id integer REFERENCES whose_row.workspaces (id),
    user_id text REFERENCES whose_row.users (id),
    access text NOT NULL CHECK (access IN ('viewer', 'editor')),
    PRIMARY KEY (workspace_id, user_id)
);

CREATE TABLE whose_row.notes (
    id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    workspace_id integer NOT NULL REFERENCES whose_row.workspaces (id),
    body text NOT NULL
);

-- The policy can check membership without granting the runtime access to the table.
CREATE FUNCTION whose_row.has_membership(target_workspace integer, editor_required boolean)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM whose_row.memberships AS membership
        WHERE membership.workspace_id = target_workspace
          AND membership.user_id = current_setting('whose_row.user_id', true)
          AND (NOT editor_required OR membership.access = 'editor')
    );
$$;

REVOKE EXECUTE ON FUNCTION whose_row.has_membership(integer, boolean) FROM PUBLIC;
GRANT USAGE ON SCHEMA whose_row TO whose_row_runtime, whose_row_membership_admin;
GRANT EXECUTE ON FUNCTION whose_row.has_membership(integer, boolean) TO whose_row_runtime;
GRANT SELECT, INSERT, UPDATE, DELETE ON whose_row.memberships TO whose_row_membership_admin;

GRANT SELECT ON whose_row.notes TO whose_row_runtime;
GRANT INSERT (workspace_id, body), UPDATE (body) ON whose_row.notes TO whose_row_runtime;

ALTER TABLE whose_row.notes ENABLE ROW LEVEL SECURITY;

CREATE POLICY notes_select ON whose_row.notes
    FOR SELECT TO whose_row_runtime
    USING (whose_row.has_membership(workspace_id, false));

CREATE POLICY notes_insert ON whose_row.notes
    FOR INSERT TO whose_row_runtime
    WITH CHECK (whose_row.has_membership(workspace_id, true));

CREATE POLICY notes_update ON whose_row.notes
    FOR UPDATE TO whose_row_runtime
    USING (whose_row.has_membership(workspace_id, true))
    WITH CHECK (whose_row.has_membership(workspace_id, true));

COMMIT;
