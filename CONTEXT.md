# ConnectMe

> Definitions only. Decisions and their reasons live in [docs/DECISIONS.md](docs/DECISIONS.md); new decisions are numbered from 238.

ConnectMe is a dating app where members choose how visible to be: out in the open, anonymous until both sides agree, or only to other guests during a hotel stay. This file fixes the words the team and the code use for the same things.

## Language

### Likes and matches

A member gives one of three answers to another: two kinds of yes (**Like**, **Super like**) and one no (**Pass**). **Boost** is a separate tool and is not an answer.

**Like**:
One member's yes to another member. A like is not a match until the other member has said yes too. "Swipe" is the gesture; "like" is the decision.
_Avoid_: Heart, interest, swipe right

**Super like**:
A like that costs coins and tells the other member you went out of your way.
_Avoid_: Premium like

**Pass**:
One member's no to another member. A pass is not a block.
_Avoid_: Reject, dislike

**Boost**:
Thirty minutes of being shown to more people. It is not an answer to anyone and has nothing to do with likes.
_Avoid_: Spotlight

**Match**:
The relationship created when members have both said yes to each other. A two-person match has one conversation; a group match has its own (see **Group match**). (Data note: the status column can hold matched, pending or rejected. Pending is never used, so do not build on it. Rejected means the match was ended by a block, not that a member passed. The ID check has its own, unrelated rejected state.)
_Avoid_: Connection, pairing

**Conversation**:
The encrypted message thread that belongs to a match. A match with no messages in it is a valid state.
_Avoid_: Chat room, inbox thread

**Random pairing**:
An anonymous conversation with a stranger that expires after 10 minutes unless both members keep it. It becomes a **Match** only when both keep it. (Data note: stored in the matches table with origin random, always Incognito, and not yet a match until both members are in the kept-by list.)
_Avoid_: Random match, roulette

### How a member appears

**Mode**:
How a member appears to others: Open shows their name and photos; Incognito hides them until both sides agree. (Data note: the mode column also stores hotel for historical reasons — treat that as a Hotel stay, not a third mode.)
_Avoid_: Visibility, privacy setting

**Hotel stay**:
A check-in at a hotel that makes a member visible only to other guests there, and that expires. Everything tied to a stay is deleted after it ends.
_Avoid_: Hotel mode, hotel session

### Profile

**Prompt**:
A question picked from a fixed list, for members to answer (not the answer; see **Profile prompt**).
_Avoid_: Question card, icebreaker

**Profile prompt**:
One prompt together with the member's answer, shown in one of the slots on their profile.
_Avoid_: Prompt card

**Prompt answer**:
Only the member's own text in reply to a prompt.
_Avoid_: Response, reply

### Groups

**Group**:
A party of 2 to 6 friends who sign up together for a group date.
_Avoid_: Team, squad

**Double**:
A group of exactly 2. A double is a kind of group. (Data note: the type column stores double or group separately, and a group-type party can also have two members.)
_Avoid_: Couple

**Group match**:
The relationship created when two groups have said yes to each other. It has its own conversation.
_Avoid_: Group pairing

**Group date**:
The outing a group match plans together.
_Avoid_: Meetup, event

### Gifts and levels

**Gift**:
A catalogue item with a price in coins that one member sends to another. Gifts are what **Levels** are earned from.
_Avoid_: Present, tip

**Level**:
A position from 1 to 30 on one of two ladders, derived from lifetime gifts and never bought: **Charm** from coins received, **Supporter** from coins sent. A member sits on both ladders at once. Charm shows on a visible profile by default; Supporter is private unless the member shows it. Not a **Tier**.
_Avoid_: Badge, rank, status

### Social

**Follow**:
One member choosing to see another's **Posts** and **Clips**. It needs no approval, never creates a match or a conversation, and does not tell the followed member. Only members who appear in full can be followed. It is deleted if either member blocks the other.
_Avoid_: Subscribe, friend

**Post**:
An item a member shares in the feed. The kinds are still to be settled.
_Avoid_: Status, update

**Clip**:
A short video a member shares, with a caption.
_Avoid_: Short, reel

### Money

**Coin**:
The in-app currency, bought in packs and spent on super likes, boosts and group-date fees.
_Avoid_: Credit, token

**Tier**:
A membership level (Silver, Gold or Platinum) that decides what perks a member has. Tiers are cumulative: each includes everything the one below it does. A free member has no tier at all; there is no named free tier.
_Avoid_: Level, rank, free tier

**Subscription**:
The paid, renewing arrangement that gives a member a tier.
_Avoid_: Membership

**Plan**:
One tier sold for one billing period, with its price, as offered at checkout. Only monthly plans exist today, so each tier has exactly one plan.
_Avoid_: Package

### Safety

**Block**:
One member cuts another off: they stop seeing each other, any match between them ends, and its conversation is deleted. When the match is a group match, it ends for everyone in it, and the blocker's group stays as it is (see decisions 238 and 239).
_Avoid_: Ban, mute

**Report**:
A complaint to staff about a member or a message. Reporting never blocks.
_Avoid_: Flag

## Decided, not yet built

Remove each one when the code does it.

- A block between two members of a group match ends the whole group match. Today it ends only two-person matches.
- Blocking deletes the conversation at once. Today it is deleted when the retention job next runs.
- Whether a device's local copy of a deleted conversation is cleared when the server deletes it has not been checked.

## Open questions

- What are the kinds of **Post**, and what should a member's yes on a post or clip be called, so it is never confused with a **Like**?
