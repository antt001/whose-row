BEGIN;
SET LOCAL ROLE whose_row_owner;

INSERT INTO whose_row.workspaces (id, name) VALUES
    (1, 'Harbor'),
    (2, 'Orchard');

INSERT INTO whose_row.users (id, name) VALUES
    ('mira', 'Mira'),
    ('eli', 'Eli'),
    ('noa', 'Noa'),
    ('sam', 'Sam');

INSERT INTO whose_row.memberships (workspace_id, user_id, access) VALUES
    (1, 'mira', 'viewer'),
    (1, 'eli', 'editor'),
    (1, 'noa', 'editor'),
    (2, 'noa', 'editor');

INSERT INTO whose_row.notes (workspace_id, body) VALUES
    (1, 'Harbor launch checklist'),
    (2, 'Orchard planting schedule');

COMMIT;
