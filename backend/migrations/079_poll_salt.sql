-- Most Likely To lists the members of both groups of a group match. It used to
-- name each candidate by their profile reference, the same value they have in
-- the nearby feed, so an anonymous member of the other group could be matched
-- to their nearby card. A candidate is now named by a handle derived from this
-- per-round salt and the member, so it means nothing outside that one round.
-- The salt never leaves the server.
ALTER TABLE group_polls ADD COLUMN salt TEXT NOT NULL DEFAULT gen_random_uuid()::text;
