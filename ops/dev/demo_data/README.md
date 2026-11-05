# Demo data for a phone or emulator (local dev only)

Fills a test account with realistic content so every screen can be judged: ten members
(`@dummy.example.test`) with photos, bios, status lines, details and prompts, plus likes, matches,
two group invitations and a joined group, a hotel stay with guests and a board, gifts and followers.
Then real encrypted conversations (a poll and a date invite included).

```bash
export DEMO_PW='a-throwaway-password'          # for the demo members; local database only
py ops/dev/demo_data/seed.py                   # members, matches, groups, hotel (backs up the account first)
cd mobile && DUMMY_PW="$DEMO_PW" flutter test tool/seed_chats_demo_test.dart   # conversations
```

Open each chat once on the phone: messages are end-to-end encrypted, so they decrypt there.

Remove it all, and restore the account's profile from the backup in `.state/`:

```bash
py ops/dev/demo_data/remove.py
```

Registration is limited to 10 an hour from one address; the seed keeps members it already made and
only creates the missing ones. The default account is `reporter@example.test` (`DEMO_ACCOUNT` changes it).
