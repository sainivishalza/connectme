-- A like can point at the one prompt or photo that caused it ("prompt:1", "photo:0").
-- Only a position is stored, never text: the receiver's app looks the position up in
-- their own profile. The database itself refuses anything but the nine valid values.
-- It is shown under the same rule as the note on the like, only when the sender is
-- visible in full, and it goes away with the swipe.
ALTER TABLE swipes ADD COLUMN about VARCHAR(10)
    CHECK (about IN ('prompt:0', 'prompt:1', 'prompt:2', 'photo:0', 'photo:1', 'photo:2', 'photo:3', 'photo:4', 'photo:5'));
