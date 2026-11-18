-- One gentle reminder per match, ever: a row means "this match was nudged". It holds
-- no text and no names, and goes with the match (cascade) if the match is deleted.
CREATE TABLE match_nudges (
    match_id UUID PRIMARY KEY REFERENCES matches(id) ON DELETE CASCADE,
    sent_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
