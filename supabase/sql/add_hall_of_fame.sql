-- ============================================================================
-- HALL OF FAME
-- ============================================================================
-- Run this once in the Supabase SQL Editor if it hasn't been run already.
-- Safe to re-run, and safe even if an earlier attempt at this table already
-- partially ran - every column is added with "add column if not exists"
-- rather than assumed to already be there from a single CREATE TABLE.
--
-- One table backs two kinds of entry, both shown together in one feed on the
-- new "Hall of Fame" page (see renderHallOfFamePage() in public/index.html):
--
--   1. "season_champion" - captured automatically the moment an admin clicks
--      "Start New Season" (see captureSeasonHallOfFameChampions()/
--      startNewSeason() in public/index.html). Right before that season's
--      ratings are reset, whoever is currently top of the Mixed board and
--      top of the Women's Rankings board (each requiring at least
--      HALL_OF_FAME_MIN_SEASON_GAMES games played that season, so one lucky
--      newcomer can't walk away "Season Champion") gets a row here. If
--      nobody on a board qualifies, no entry is created for it - an admin
--      can always add one by hand afterwards.
--
--   2. "manual" - free-form entries an admin adds from the "Manage Hall of
--      Fame" admin panel: a title, an optional free-text category (e.g.
--      "Randomizer Winner", "Win Streak Record", "Tournament Winner" - no
--      fixed list, so new award types never need a code change), an optional
--      linked player name, a date, a description, and an optional photo.
--
-- Every entry is fully admin-editable/deletable afterwards (including
-- season_champion entries - e.g. to add a photo once one's available), from
-- the same "Manage Hall of Fame" panel.
-- ============================================================================

create table if not exists hall_of_fame (
  id uuid primary key default gen_random_uuid()
);

-- 'season_champion' | 'manual'
alter table hall_of_fame add column if not exists entry_type text not null default 'manual';
-- 'mixed' | 'womens' - only set when entry_type = 'season_champion'
alter table hall_of_fame add column if not exists board text;
alter table hall_of_fame add column if not exists season_id uuid references seasons(id);
-- Denormalised snapshot of the season's name at capture time, so this
-- entry's title/description still read sensibly even if a season is ever
-- renamed later.
alter table hall_of_fame add column if not exists season_name text;
alter table hall_of_fame add column if not exists player_name text;
-- The player's rating at the moment a season_champion entry was captured.
alter table hall_of_fame add column if not exists rating integer;
alter table hall_of_fame add column if not exists title text;
alter table hall_of_fame add column if not exists category text;

-- If supabase/sql/add_randomizer_tables.sql was run before this file (the
-- normal order, since the Randomizer predates this Hall of Fame feature),
-- "category", "position" and "player_name" already exist on this table as
-- its Randomizer-era, Randomizer-specific columns - NOT NULL with no
-- default. "add column if not exists" above/below is then a no-op and
-- those NOT NULL constraints survive untouched, but captureSeasonHallOfFame
-- Champions()/addHallOfFameEntry() in public/index.html (the
-- "season_champion"/"manual" entries this file is actually for) never set
-- "position" at all, and only set "category"/"player_name" when the admin
-- happened to fill them in - so inserting a season champion, or a manual
-- entry with no category or no linked player, fails with e.g.
-- 'null value in column "position" of relation "hall_of_fame" violates
-- not-null constraint'. Make sure "position" exists (so this also works on
-- an install that never ran the Randomizer migration) and relax all three
-- to nullable either way - the Randomizer's own finalizeRandomizerEvent()
-- always supplies real values for all three, so this takes nothing away
-- from it.
-- The rest of the Randomizer-era columns (see
-- supabase/sql/add_randomizer_tables.sql), added here too so this
-- migration is order-independent: if it's run before that one (e.g. a
-- fresh install that adds Hall of Fame before ever touching the
-- Randomizer), finalizeRandomizerEvent() would otherwise later fail with
-- "column ... does not exist" the first time an admin ends a Randomizer
-- event, since "create table if not exists hall_of_fame" in that file is a
-- no-op once this one has already created the table.
alter table hall_of_fame add column if not exists event_id uuid references events(id);
alter table hall_of_fame add column if not exists event_title text;
alter table hall_of_fame add column if not exists event_date date;
alter table hall_of_fame add column if not exists position integer;
alter table hall_of_fame add column if not exists total_points integer not null default 0;
alter table hall_of_fame add column if not exists wins integer not null default 0;
alter table hall_of_fame alter column category drop not null;
alter table hall_of_fame alter column position drop not null;
alter table hall_of_fame alter column player_name drop not null;

alter table hall_of_fame add column if not exists description text;
alter table hall_of_fame add column if not exists photo_url text;
alter table hall_of_fame add column if not exists entry_date date not null default current_date;
alter table hall_of_fame add column if not exists created_at timestamptz not null default now();

-- `title` is logically required (enforced in the app's add/edit form) but is
-- added above without "not null" so this migration can never fail/abort on a
-- table that already has rows with no title backfilled - tighten it here
-- instead, after any existing rows have had a chance to get a real value.
update hall_of_fame set title = coalesce(title, 'Untitled entry') where title is null;
alter table hall_of_fame alter column title set not null;

-- Same "no RLS, client code is the boundary" posture as the rest of this
-- schema - see the note near the top of the main inline schema comment in
-- public/index.html.
alter table hall_of_fame disable row level security;

create index if not exists hall_of_fame_entry_date_idx on hall_of_fame (entry_date desc);
