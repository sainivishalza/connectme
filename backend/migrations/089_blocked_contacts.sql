-- People a member never wants to meet, named by email or phone number, whether
-- or not they have an account. Only a hash and a masked hint are kept.
CREATE TABLE blocked_contacts (
    id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id      UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    contact_hash TEXT NOT NULL,
    hint         TEXT NOT NULL,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (user_id, contact_hash)
);
CREATE INDEX idx_blocked_contacts_hash ON blocked_contacts (contact_hash);

-- A block that came from the list above is lifted when the entry is removed; a
-- block made by hand is not.
ALTER TABLE blocks ADD COLUMN from_contact BOOLEAN NOT NULL DEFAULT FALSE;
