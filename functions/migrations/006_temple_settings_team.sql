-- What a temple's admin sets in the app, and who added whom.

-- Temple settings: the details printed on receipts, and the colour of its app.
alter table temples add column name_bo text not null default '';
alter table temples add column address text not null default '';
alter table temples add column charity_registration text not null default '';
alter table temples add column signatory text not null default '';
-- One of the app's accents. The names are listed in
-- src/features/temples/temple.ts, which is what checks them.
alter table temples add column accent text not null default 'maroon';

-- A temple added from the app: the email of the admin who added it, and the
-- id their request carried, so that a request sent twice adds one temple.
-- Both are null for a temple the operator registered.
alter table temples add column created_by text check (created_by = lower(created_by));
alter table temples add column request_id uuid unique;

-- The email of the admin who put this person on the team. Null if the
-- operator did.
alter table temple_staff add column invited_by text check (invited_by = lower(invited_by));
