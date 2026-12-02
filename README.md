# whose-row

A runnable PostgreSQL row-level security example for a shared notes app.

## Run the checks

With Docker running, execute this from the repository root.

```sh
./verify
```

The script starts a disposable `postgres:17.12` container, loads the schema
and fictional seed data, and runs checks as the runtime role, table owner,
and membership admin. The container uses an in-memory data directory and has
no external network or published ports. The script prints the server version,
stops on an unexpected result, and removes the container on exit.

All 19 checks passed via `./verify` on PostgreSQL **17.12** in Docker on
2026-12-02. The follow-up Docker run also confirmed the `set_config`
success notice in the [expected output](expected-output.txt).

## Who can see each row?

Harbor and Orchard share the same `notes` table. A viewer can read workspace
notes. An editor can also create notes and update their bodies. Access is
decided for each workspace independently.

| User | Harbor | Orchard |
| --- | --- | --- |
| Mira | Viewer | No membership |
| Eli | Editor | No membership |
| Noa | Editor | Editor |
| Sam | No membership | No membership |

## Roles and request identity

- The setup connection creates the database roles and uses
  `whose_row_owner` to create the tables, policies, and seed data. The owner
  is a `NOLOGIN` role.
- `whose_row_runtime` is the shared login for notes queries. It has no direct
  access to the memberships table. A narrowly scoped `SECURITY DEFINER`
  function reads membership as the owner and returns a boolean for the
  workspace and current request.
- `whose_row_membership_admin` can read, add, change, and remove memberships.
  It has no grants on the notes table.

In an app, a trusted backend authenticates the caller and sets
`whose_row.user_id` to the authenticated user's ID inside the same
transaction as the notes queries. In `psql`, use `SET LOCAL` with a literal.

```sql
BEGIN;
SET LOCAL whose_row.user_id = 'mira';
SELECT body FROM whose_row.notes;
COMMIT;
```

A plain `SET` persists after commit, so the next request to reuse the pooled
connection could run with the previous user's ID. `SET LOCAL` expires at
transaction end. A request with no identity sees zero notes.

`SET LOCAL` accepts a literal value in SQL. To bind a parameter in app code,
use `set_config` with `true` as its third argument to give it the same
transaction scope. This Node.js example takes the ID from authentication
and uses one client from a `pg` pool configured as `whose_row_runtime`.

```js
async function listNotes(pool, authenticatedUserId, workspaceId) {
  const client = await pool.connect();
  let discard = false;
  try {
    await client.query('BEGIN');
    await client.query("SELECT set_config('whose_row.user_id', $1, true)", [authenticatedUserId]);
    const { rows } = await client.query(
      'SELECT body FROM whose_row.notes WHERE workspace_id = $1', [workspaceId]);
    await client.query('COMMIT');
    return rows;
  } catch (error) {
    await client.query('ROLLBACK').catch(() => { discard = true; });
    throw error;
  } finally {
    client.release(discard);
  }
}
```

RLS can catch a missing or incorrect workspace filter in the trusted
backend. Anyone who can run arbitrary SQL as the runtime role can set the
identity themselves, so keep that connection and the ID it receives under
the backend's control.

### How the policy checks membership

`whose_row.has_membership` runs with the owner's privileges so it can read
`whose_row.memberships`. It returns only a boolean for the current identity
and requested workspace. The fixed `search_path` resolves built-in names
before temporary objects, and the table name is schema-qualified.
`setup.sql` revokes the default public execute privilege and grants it to
the runtime role.

## Grants and policies

The runtime role has `SELECT` on notes, `INSERT` on `workspace_id` and
`body`, and `UPDATE` on `body` alone. Even Noa, who can edit in both
workspaces, gets a permission error when updating `workspace_id`. The
runtime role cannot delete notes.

`USING` filters existing rows. On a read it determines which notes are
visible. On an update it limits which notes can be targeted. `WITH CHECK`
validates the proposed row on insert or update. A proposed row that fails the
check raises an error. The column grant prevents a workspace move here.
The update policy's `WITH CHECK` would still require editor access to the
destination workspace if a future migration granted updates to `workspace_id`.

PostgreSQL normally lets table owners bypass RLS. This example uses that
behavior to seed the table. `ALTER TABLE ... FORCE ROW LEVEL SECURITY` makes
the owner subject to policies too. The notes policies apply only to the
runtime role, so under `FORCE` the owner gets PostgreSQL's default deny.
The owner check rolls back the change. Superusers and roles with
`BYPASSRLS` still bypass RLS under `FORCE`. [PostgreSQL row security documentation](https://www.postgresql.org/docs/17/ddl-rowsecurity.html)

## Expected results

| Check | Result |
| --- | --- |
| Mira reads notes without a workspace filter | One note, `Harbor launch checklist` |
| Mira queries Orchard | Zero rows |
| Mira tries to update a Harbor note | `UPDATE 0` |
| Mira tries to insert into Harbor | `new row violates row-level security policy for table "notes"` (`42501`) |
| Eli creates and edits a Harbor note | The updated body is `Edited Harbor note` |
| Eli tries to update or insert in Orchard | `UPDATE 0`. The insert returns `new row violates row-level security policy for table "notes"` (`42501`). |
| Noa tries to change a note's workspace ID or delete notes | `permission denied for table notes` (`42501`) |
| Runtime attempts to add, change, or remove a membership | `permission denied for table memberships` (`42501`) |
| Sam queries notes, or a request has no identity | Zero rows |
| Mira sets her identity with `set_config` | One note, `Harbor launch checklist` |
| Same runtime connection starts a new transaction after Mira's commit | Zero rows |
| Table owner queries with Sam's identity | Two rows. With `FORCE ROW LEVEL SECURITY`, zero rows. |
| Membership admin adds, changes, and removes a membership | All operations succeed |

A successful run ends with `All checks passed.`. The setup and seed data are
in [setup.sql](setup.sql) and [seed.sql](seed.sql). The assertions are in
[verify-runtime.sql](verify-runtime.sql), [verify-owner.sql](verify-owner.sql),
and [verify-memberships.sql](verify-memberships.sql).
