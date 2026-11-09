-- "Active today / this week" on profile cards, with a switch to hide it.
-- last_seen_at is written at most every five minutes while a member uses the app.
-- It is separate from last_active, which only orders search results and is
-- written when a profile is edited. show_last_seen is the member's choice: when
-- it is off they neither show it nor see it on others (as with read receipts).
ALTER TABLE profiles
  ADD COLUMN last_seen_at   TIMESTAMPTZ,
  ADD COLUMN show_last_seen BOOLEAN NOT NULL DEFAULT TRUE;
