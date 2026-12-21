-- ============================================================================
-- HALL OF FAME
-- ============================================================================
-- Run this once in the Supabase SQL Editor if it hasn't been run already.
-- Safe to re-run (every statement is "if not exists").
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
  id uuid primary key default gen_random_uuid(),
  -- 'season_champion' | 'manual'
  entry_type text not null default 'manual',
  -- 'mixed' | 'womens' - only set when entry_type = 'season_champion'
  board text,
  season_id uuid references seasons(id),
  -- Denormalised snapshot of the season's name at capture time, so this
  -- entry's title/description still read sensibly even if a season is ever
  -- renamed later.
  season_name text,
  player_name text,
  -- The player's rating at the moment a season_champion entry was captured.
  rating integer,
  title text not null,
  category text,
  description text,
  photo_url text,
  entry_date date not null default current_date,
  created_at timestamptz not null default now()
);

-- Same "no RLS, client code is the boundary" posture as the rest of this
-- schema - see the note near the top of the main inline schema comment in
-- public/index.html.
alter table hall_of_fame disable row level security;

create index if not exists hall_of_fame_entry_date_idx on hall_of_fame (entry_date desc);
