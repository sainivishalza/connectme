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
A like that tells the other member you went out of your way. It costs coins, except for the daily allowance that a **Tier** includes.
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

**Incognito match**:
A two-person match made when at least one of the two members was Incognito at that moment (a **Hotel stay** outranks Incognito; see **Hotel match**). Both members stay anonymous to each other until both have revealed, including an Open member matched with an Incognito one. The match keeps the mode it was made in, so neither member can unmask themselves by switching their own mode. (Data note: the match mode is the stricter of the two members' modes, hotel then incognito then open, and never changes.)
_Avoid_: Anonymous match

**Hotel match**:
A two-person match made when at least one of the two members was on a Hotel stay. It is tied to the earlier-ending stay and goes with it. Like an Incognito match, it stays anonymous until both members have revealed.

**Reveal**:
Both members of a two-person match showing who they are to each other. It happens in one of two ways: both press reveal, or one proposes a time between 1 and 72 hours ahead and the other accepts within 24 hours, and the reveal then happens by itself at that time, or at once if the time has already passed. Either member can cancel a proposal or an agreed time. A reveal cannot be taken back; only ending the match undoes it, and ending the match before an agreed time cancels it. The scheduled reveal is carried out by the server, whether or not either phone is on. Group matches have no reveal. (Data note: a match is revealed when both members have a reveal recorded. It keeps its Incognito mode, there is no separate revealed state, and one member's reveal alone shows nothing.)
_Avoid_: Unmask, unlock

### Trust

Never say "verified" on its own: it means one of two different things.

**Email confirmed**:
The member followed the link sent to their email. It is required before an **ID verified** check can start, before a member can be followed, and before a member can reply "that's me" to a **Missed connection**. (Data note: the is_verified column.)
_Avoid_: Verified, email verified

**ID verified**:
The member passed the ID check. It requires **Email confirmed** first. (Data note: the id_verified_at column.)
_Avoid_: Verified, ID confirmed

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
One member choosing to see another's **Posts** and **Clips**. It needs no approval, never creates a match or a conversation, and does not tell the followed member. Only a member in Open mode (so not Incognito and not on a **Hotel stay**) who is not **Invisible** and is **Email confirmed** can be followed. It is deleted if either member blocks the other.
_Avoid_: Subscribe, friend

**Invisible**:
A switch that hides a member from nearby search and from being followed, without changing their **Mode**. It is a perk of the Gold and Platinum **Tiers** and is turned off automatically when the member no longer has it.
_Avoid_: Hidden, stealth

**Post**:
An item a member shares in the feed, in one of four kinds: **Moment**, **Universe post**, **Missed connection** or **Community post**.
_Avoid_: Status, update

**Moment**:
A **Post** pinned to where the member is, under their own name.
_Avoid_: Story

**Universe post**:
A **Post** pinned to where the member is, under an **Alias** instead of their name.
_Avoid_: Anonymous post

**Alias**:
A two-word nickname (an adjective and a noun) picked at random for the author of a **Universe post**. In comments under one post a person keeps the same nickname, and it cannot be linked to the same person under another post.
_Avoid_: Handle, username

**Missed connection**:
A **Post** by a guest on a **Hotel stay** about someone they noticed there. Only a member on a Hotel stay at the same hotel who is **Email confirmed** can reply "that's me", never the author and never someone either side has blocked.
_Avoid_: Missed match

**Community**:
A nearby interest group that people near a place can join, with a feed only its members see. Every hotel also has an automatic Community of its guests. Not a **Group**.
_Avoid_: Forum, group

**Community post**:
A **Post** in a **Community**'s feed, seen only by its members.

**Reaction**:
A member's yes on a **Post** or a **Clip**. It never creates a match, a conversation or a **Like**. The app may say "like" on a post; docs and code say Reaction, and a bare "like" in docs always means a **Like** on a person.
_Avoid_: Like (on a post or clip)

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

- Should **Reveal** apply to a **Hotel match**? Today a Hotel match stays anonymous until both reveal and a reveal can be proposed on it, so guests do not simply see each other.