-- A drink's sender is kept on the server for 30 days after the sender's stay
-- ends, so that a drink can still be reported and traced after the stay's other
-- data has been deleted (24 hours after checkout). The recipient's app never
-- receives anything that names the sender.
--
-- hotel_id is kept on the drink because the check-in it came from is deleted
-- first. checkin_id is cleared (not the drink deleted) when that happens, and
-- kept_until is set then; the retention job deletes the drink at kept_until
-- unless an open report is about it.

ALTER TABLE hotel_drinks ADD COLUMN hotel_id UUID REFERENCES hotels(id) ON DELETE SET NULL;
UPDATE hotel_drinks d SET hotel_id = c.hotel_id FROM hotel_checkins c WHERE c.id = d.checkin_id;

ALTER TABLE hotel_drinks ADD COLUMN kept_until TIMESTAMPTZ;

ALTER TABLE hotel_drinks ALTER COLUMN checkin_id DROP NOT NULL;
ALTER TABLE hotel_drinks DROP CONSTRAINT hotel_drinks_checkin_id_fkey;
ALTER TABLE hotel_drinks ADD CONSTRAINT hotel_drinks_checkin_id_fkey
  FOREIGN KEY (checkin_id) REFERENCES hotel_checkins(id) ON DELETE SET NULL;

CREATE INDEX idx_hotel_drinks_kept ON hotel_drinks (kept_until) WHERE kept_until IS NOT NULL;
