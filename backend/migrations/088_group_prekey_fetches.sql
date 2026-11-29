-- The one-to-one rule of migration 032, for groups: at most one one-time prekey
-- per requester, group conversation and member each day. A repeat request still
-- gets the identity and signed prekey (X3DH works without a one-time prekey), so
-- the app can look for members who set up keys later without using up everyone's
-- single-use keys.
CREATE TABLE group_prekey_fetches (
  group_match_id UUID NOT NULL REFERENCES group_matches(id) ON DELETE CASCADE,
  requester      UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  owner          UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  fetched_at     TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (group_match_id, requester, owner)
);
