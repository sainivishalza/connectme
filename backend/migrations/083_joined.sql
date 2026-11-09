-- "Member since <month>" on profile cards, with the member's choice to hide it.
-- The date itself is users.created_at; only the month is ever sent to anyone.
ALTER TABLE profiles ADD COLUMN show_joined BOOLEAN NOT NULL DEFAULT TRUE;
