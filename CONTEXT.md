# ConnectMe

> Definitions only. Decisions and their reasons live in [docs/DECISIONS.md](docs/DECISIONS.md); new decisions are numbered from 238.

ConnectMe is a dating app where members choose how visible to be: out in the open, anonymous until both sides agree, or only to other guests during a hotel stay. This file fixes the words the team and the code use for the same things.

## Language

### People

**Member**:
Anyone with an account. Staff are Members first and keep full dating-app access.
_Avoid_: User, customer

**Staff**:
Members who also work on safety and running the app, as a moderator or an admin. The difference between the two is permissions, not terminology: a moderator reviews reports and bans members; an admin can do that and also manage hotels and read the audit log. Say "moderator" or "admin" when only one is meant, because "Staff can manage hotels" is true only of admins. (Data note: the role column holds user, moderator or admin; "Member" and "Staff" are glossary words, not stored values.)
_Avoid_: Employee, mod

**Guest**:
A Member on a current **Hotel stay**, as seen by others at the same hotel, who share the **Hotel board**. A Guest is derived from an active stay and is never stored as a role.
_Avoid_: Visitor

### Likes and matches

A member gives one of three answers to another: two kinds of yes (**Like**, **Super like**) and one no (**Pass**). **Boost** is a separate tool and is not an answer.

**Like**:
One member's yes to another member. A like is not a match until the other member has said yes too. "Swipe" is the gesture; "like" is the decision.
_Avoid_: Heart, interest, swipe right

**Super like**:
A like that tells the other member you went out of your way. Each day a **Tier** includes an allowance of free super likes (Silver and above get 5; free members get none); beyond it a super like costs 5 coins. A super like also counts toward the daily limit of 50 likes that applies to members without unlimited likes. The day resets at midnight UTC, not at the member's local midnight.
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
An anonymous conversation with a stranger that expires after 10 minutes unless both members keep it. It becomes a **Match** only when both keep it. Until both have revealed, the stranger is shown under an alias that names the pairing and not their profile, with only the interests you share, so they cannot be found among nearby cards; report and block go by the pairing. (Data note: stored in the matches table with origin random, always Incognito, and not yet a match until both members are in the kept-by list.)
_Avoid_: Random match, roulette

### How a member appears

**Mode**:
How a member appears to others: Open shows their name and photos; Incognito hides them until both sides agree. **Invisible** is not a Mode and plays no part in the mode a match gets. (Data note: the mode column also stores hotel for historical reasons — treat that as a Hotel stay, not a third mode.)
_Avoid_: Visibility, privacy setting

**Hotel check-in**:
A member arriving at a hotel, inside its area, to start a **Hotel stay**. Always say "Hotel check-in", never a bare "check-in"; the safety feature has its own (see **Safety check-in**).
_Avoid_: Check-in (alone)

**Stay purpose**:
Why a **Guest** is at the hotel, chosen for their stay: on a business trip, looking for company, or happy to show others around. It shows on the guest's card in the Hotel guest feed and can filter that feed, and it ends with the stay. It is not a **Goal**, and "looking for company" is not the app's Goal filter. (Data note: stored as traveler mood, with the values business, company and guide.)
_Avoid_: Mood, traveler mood

**Hotel stay**:
The period after a **Hotel check-in** in which a member is visible only to other guests of that hotel. It ends when the member checks out, reaches the longest stay allowed, or leaves the hotel's area. Everything tied to a stay is kept for 24 hours after it ends and then deleted, except the private note of who sent each **Drink**, kept 30 days.
_Avoid_: Hotel mode, hotel session

**Incognito match**:
A two-person match made when at least one of the two members was Incognito at that moment (a **Hotel stay** outranks Incognito; see **Hotel match**). Both members stay anonymous to each other until both have revealed, including an Open member matched with an Incognito one. The match keeps the mode it was made in, so neither member can unmask themselves by switching their own mode. (Data note: the match mode is the stricter of the two members' modes, hotel then incognito then open, and never changes.)
_Avoid_: Anonymous match

**Hotel match**:
A two-person match made when at least one of the two members was on a Hotel stay. Like an Incognito match, it stays anonymous until both members have revealed. It is tied to the earlier-ending stay. When that stay ends the match is not ended and nothing is revealed; for the next 24 hours the match stays anonymous and **Reveal** still works, and then the match, its conversation and any agreed reveal time are deleted with the rest of the stay's data.

**Reveal**:
Both members of a two-person Incognito or Hotel match showing who they are to each other. It shows who someone is, never where they are. It happens in one of two ways: both press reveal, or one proposes a time between 1 and 72 hours ahead and the other accepts within 24 hours, and the reveal then happens by itself at that time, or at once if the time has already passed. Either member can cancel a proposal or an agreed time. A reveal cannot be taken back; only ending the match undoes it, and ending the match before an agreed time cancels it. The scheduled reveal is carried out by the server, whether or not either phone is on. Group matches have no reveal, because a group match has no mode of its own.
_Avoid_: Unmask, unlock

**Revealed**:
The state of a two-person match in which both members have revealed. It is derived, never stored, and the match keeps its Incognito or Hotel mode. One member's reveal alone shows nothing.

**Voice intro**:
A clip of up to 30 seconds that a member records for their profile. They can replace or delete it at any time, and it is erased with their account. People who see the full profile can play it. In an Incognito or Hotel match it is held back until the **Voice step**.

**Voice step**:
Two members of an Incognito or Hotel match swapping **Voice intros** before they reveal. Each needs a voice intro of their own, and both must agree before either can hear the other. It may happen before a **Reveal** but is not required for one, and does not affect it.
_Avoid_: Voice reveal

### Conversations

**Disappearing message**:
A message, text or media, deleted a chosen time (5 seconds, 10 seconds, 30 seconds, 1 minute, 5 minutes, 1 hour or 24 hours) after the other person reads it. The timer starts on the read, but no message with a timer outlives 30 days from the day it was sent: it lives for the shorter of its timer from the read and 30 days from the send, read or not. This covers text and media, and group conversations too, where the timer starts when the first other member reads it (the app's controls for it in groups have not been checked). Messages already older than 30 days when the limit arrived are swept too. (Data note: stored as "burn".)
_Avoid_: Burn, self-destruct

**View-once media**:
A photo, video or voice note that the person it was sent to can open one time. It works in one-to-one conversations only, never for text, and cannot also carry a disappearing timer. The sender sees "Opened" as a status on their own message, which the other person's app reports through a hidden encrypted notice; it is not a push notification, and if the sender's app is closed it appears the next time it refreshes.
_Avoid_: Snap, one-time photo

**Security code**:
What two members of a one-to-one conversation can compare to be sure nobody is listening in. Group conversations have no security code, so their encryption cannot be checked by the members. (Data note: called the safety number in the code.)
_Avoid_: Safety number, fingerprint

**Key change**:
A member's security code changing from the one the other member's app trusted, for example after the member sets up a new phone or reinstalls. The lock appears only for the other member, whose app refuses to send until they have reviewed and trusted the new code; the member whose code changed sees no lock.

### Trust

Never say "verified" on its own: it means one of two different things.

**Email confirmed**:
The member followed the link sent to their email. It is required before an **ID verified** check can start, before a member can be followed, and before a member can reply "that's me" to a **Missed connection**. (Data note: the is_verified column.)
_Avoid_: Verified, email verified

**ID verified**:
The member passed the ID check. It requires **Email confirmed** first. (Data note: the id_verified_at column.)
_Avoid_: Verified, ID confirmed

### Compatibility

Never say "quiz" on its own: it means one of two different things.

**Compatibility quiz**:
The 30 questions a member answers once for their profile. Its questions are separate from the **Couple quiz**'s.
_Avoid_: Quiz (alone)

**Quiz percentage**:
The share of answers two members have in common, rounded to the nearest ten, shown on member cards (anonymous cards included) only when both have answered at least 8 of the same questions. It appears on cards and never in the place of a **Compatibility score**.
_Avoid_: Quiz match, match percentage

**Compatibility score**:
A number from 0 to 100, with reasons, that the **AI service** puts on a **Match**. It is worked out from the two members' interests, ages, schedules and how much they have talked (message counts only, never what was said), and not from **Compatibility quiz** answers. In an Incognito or Hotel match, reasons that would hint at age are left out until both have revealed.
_Avoid_: Match score, quiz score

**Couple quiz**:
A game two matched members play together, with answers hidden until both have finished. Its questions come from its own sets, not from the **Compatibility quiz**.
_Avoid_: Quiz (alone)

### The AI service

**AI service**:
The separate, optional system that scores **Compatibility**, screens content and runs **Wingman**. If it is down, the app keeps working with simpler fallbacks (decision 37).
_Avoid_: The AI, the bot

**Wingman**:
The optional AI helper, a part of the **AI service**. It is free to every member and has no tier or coin price, only a rate limit per member. It never sits silently in a chat: it reads only what a member puts in front of it. It does two jobs, **Reply ideas** and **Outing ideas**, and both are for groups only: the app offers them only in a group match's conversation or a group's page, and the server refuses them for anything else. A one-to-one match has no AI suggestions of any kind.
_Avoid_: Assistant, copilot

**Reply ideas**:
Up to three suggested replies from **Wingman**, available only in a group match's conversation. The member ticks between 1 and 8 recent messages; only those, labelled as the member's or someone else's, go to the AI service with no names or ids, and they are passed on without being stored or logged. Limited to 20 requests an hour.

**Outing ideas**:
**Wingman**'s suggestions for a group date: venue kinds, **Icebreakers** and a step-by-step plan for the day. Its only input is the activity, the group size and the members' public interest tags, never names, locations or chat content. Limited to 30 requests an hour. (Data note: the app's button says "Date ideas".) Not a **Date plan**.
_Avoid_: Date plan, itinerary

**Icebreaker**:
A suggested line or question for getting a conversation going. It comes from **Outing ideas** or from the curated bank the games use, and nothing limits it to a first message.
_Avoid_: Opener, prompt

### Profile

A member always has a whole profile. What a viewer is shown of it is a view, and there are two: the **Profile in full** and the **Anonymous card**. Never say a member "has" one or the other; they are shown one or the other.

**Profile in full**:
The view of a profile that shows everything: name, photos, bio, intro, status, interest tags, profile prompts, details (including height, job, education, hometown and zodiac), voice intro and badges. A viewer is shown it when the profile is their own; when they are matched and the match mode is Open (neither member was Incognito or on a Hotel stay when they matched) or both members have revealed; and, with no match, when the member is in Open mode. In a group, or a group match, each member is shown by their own current mode, because a group match has no mode of its own.
_Avoid_: Full profile, shown in full (as a thing a member owns)

**Anonymous card**:
The view that shows only interest tags, intro, status, a rounded distance, the lifestyle details (goal, kids, drinking, smoking, exercise, pets, languages) and the **Quiz percentage**. It hides name, photos, bio, profile prompts, voice intro, height, job, education, hometown and zodiac. In the Hotel guest feed it also shows the hotel name and the guest's **Stay purpose**. A **Random pairing** partner is shown an even smaller card: only the interests you share with them. An anonymous member of a group you are not in is shown only as "Anonymous", by an alias scoped to that group (`member:<group>:<n>`); n is join order and may shift when a member leaves, so it is not a stable identity.
_Avoid_: Blurred profile

**Member card**:
How a member is listed when browsing, searching, in likes and in groups. It is a way of laying a view out, not a third view: it carries the **Profile in full** or the **Anonymous card**, whichever applies to the viewer, and nothing more.

**Status**:
The short line, up to 50 characters, that everyone who sees the member can read. (Data note: stored as mood. A Hotel stay's **Stay purpose** is unrelated.)
_Avoid_: Mood

**Gender**:
The member's own: man, woman, nonbinary or other, optional. Viewers can filter nearby people by it, in their own feed only.

**Goal**:
The kind of relationship a member wants: long term, short term, casual, friends, or still figuring it out. It is on the **Anonymous card** and can be filtered on, and the app calls it "Goal" everywhere. It is not a **Stay purpose**.
_Avoid_: Looking for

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
A switch that keeps a member out of lists (nearby search, follows, leaderboards) and out of strangers' sight on shared surfaces such as comments and games, without changing their **Mode**. It is a perk of the Gold and Platinum **Tiers** and is turned off automatically when the member no longer has it. It is not a **Mode**: an Invisible member can still like and match, and the match gets its mode from the two members' modes as usual. What it does and does not do is decision 267.
_Avoid_: Incognito (a different thing)
_Avoid_: Hidden, stealth

**Post**:
An item a member shares in the feed, in one of four kinds: **Moment**, **Universe post**, **Missed connection** or **Community post**. Posts expire: a Moment after 24 hours, a Universe post after 48, a Missed connection after 72, a Community post after 14 days.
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

**Drink**:
A small anonymous hello that one **Guest** sends another at the same hotel by tapping their card and confirming. The recipient sees "Someone bought you a drink" from an anonymous guest in the Drinks tab, with no name and no way to reply; they can send a drink of their own. A Drink never creates a **Match**, a **Conversation** or a **Like**. It can go to any other Guest who is **Email confirmed**, is on a current stay at that hotel and has no block with the sender either way, including a Guest the sender is already matched with. One Drink per sender and recipient per stay; a new stay starts the count again. The recipient's app is never given anything that identifies the sender. The recipient can report a Drink from the Drinks tab without learning who sent it: the server files the report against the sender at that moment. The private note of who sent it is kept for 30 days after the sender's stay ends, and longer while an open report is about it; staff can look the sender up from the Drink's id, and each lookup is audited (decision 249).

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

**Hotel board**:
The message board that the guests of one hotel share while they are on a **Hotel stay**. Each **Board message** on it belongs to its author's stay: it leaves the board as soon as that stay ends and is deleted 24 hours later, while other guests' messages stay. A Board message is not a **Post**.
_Avoid_: Board (alone)

**Board message**:
A short note a guest leaves on a **Hotel board**. (Data note: stored as a hotel board post; it is not a **Post**.)
_Avoid_: Board post

**Forum**:
The app's area for public discussion by topic. A Forum contains **Forum Boards**, a Forum Board contains **Threads**, and a Thread contains **Replies**.

**Forum Board**:
One topic area in the **Forum**: advice, travel or a city.
_Avoid_: Board (alone)

**Thread**:
A topic started by a member in a **Forum Board**.

**Reply**:
A member's answer in a **Thread**.

### Money

**Coin**:
The in-app currency, bought in packs and spent on super likes, boosts and group-date fees.
_Avoid_: Credit, token

**Tier**:
A membership level (Silver, Gold or Platinum) that decides what perks a member has. Tiers are cumulative: each includes everything the one below it does. Silver: unlimited likes, no ads and 5 free super likes a day. Gold adds seeing who liked you, **Invisible**, one free boost a week and rewind. Platinum adds priority matching, a VIP badge and unlimited free boosts. A free member has no tier at all and none of these perks; there is no named free tier.
_Avoid_: Level, rank, free tier

**Subscription**:
The paid, renewing arrangement that gives a member a tier.
_Avoid_: Membership

**Plan**:
One tier sold for one billing period, with its price, as offered at checkout. Only monthly plans exist today, so each tier has exactly one plan.
_Avoid_: Package

### Safety

**Trusted contact**:
A person a member named, with an email address, who agreed by following an emailed link. A member can have up to three. Until the person confirms, they are not a trusted contact and are sent nothing but the request. Only the member can remove a trusted contact today; the person cannot withdraw themselves.
_Avoid_: Emergency contact

**Date plan**:
A member's note of an upcoming meeting, sent to one trusted contact: the place (free text), the time, and the time by which the member promises to check in, which is between 30 minutes and 12 hours after meeting. The member may add the name of the person they are meeting, but only if that person is shown to them in full. The person being met is never told the plan exists.
_Avoid_: Itinerary

**Safety check-in**:
The member telling their trusted contacts they are safe, which ends a **Date plan**; or cancelling the plan if the date is off. Always say "Safety check-in", never a bare "check-in" (see **Hotel check-in**). The member is reminded 15 minutes before the deadline and can extend it only while the plan is still active, up to three times, by 15 minutes to 2 hours each time; the reminder then counts from the new deadline. An extension is not a grace period: it works only until the safety job, which runs every minute, marks the plan alerted, so at most about a minute after the deadline. If the deadline passes with no check-in, every confirmed trusted contact of the member is emailed at once (and texted, where that contact confirmed a phone number), with no grace period, the plan's own contact first. The email names the member, the place, the meeting time and the missed deadline, and tells the contact to try to reach them and, if worried, to contact emergency services themselves. It carries no live location. ConnectMe itself contacts only the member's confirmed trusted contacts, never emergency services.
_Avoid_: Date check-in, check-in (alone)

**Block**:
One member cuts another off: they stop seeing each other, any match between them ends, and its conversation is deleted. When the match is a group match, it ends for everyone in it, and the blocker's group stays as it is (see decisions 238 and 239).
_Avoid_: Ban, mute

**Report**:
A complaint to staff about a member or a message. Reporting never blocks.
_Avoid_: Flag

## Words in the code but not in the product now

These features were removed from the first launch on 2026-10-29 (decision 245). Their words still exist in the code, the data and old documents. They are not acceptable in UI copy or in new code, only in historical references. The code is kept at the git tag `archive/full-scope`; the Live and Audio code is also still in the tree, mounted only by a setting production refuses (decision 268); see `docs/FEATURES.md`.

- **Live room** (live streaming): Removed from MVP (2026-10-29). See FEATURES.md.
- **Live stage**, **Co-host**, **Live poll**: Removed from MVP (2026-10-29). See FEATURES.md.
- **Audio room**: Removed from MVP (2026-10-29). See FEATURES.md.
- **Host payout** and **Partner booking**: Removed from MVP (2026-10-29). See FEATURES.md.

Deprecated, no longer collected:

- **Looking for** (a value of men, women or everyone that Edit profile once saved): nothing ever read it, so setting it did nothing, and it is close to sexual-orientation data. The app no longer asks for it, the server accepts and drops it from older app builds, and it is no longer returned or exported. Values saved earlier stay in the database untouched until the owner approves a purge with a backup (decision 253). It is not a glossary term and must not be built on. The relationship goal is **Goal**.

## Decided, not yet built

Remove each one when the code does it.

- A block between two members of a group match ends the whole group match. Today it ends only two-person matches.
- Blocking deletes the conversation at once. Today it is deleted when the retention job next runs.
- Whether a device's local copy of a deleted conversation is cleared when the server deletes it has not been checked.

## Open questions

- Should members be able to say which genders they want to see, and should that work in both directions? Today only a one-way **Gender** filter the viewer sets exists.
- Should ConnectMe ever contact emergency services itself, or only its member's trusted contacts? Today it never does, and the alert email tells the contact to.
- Should a **Trusted contact** be able to withdraw themselves, for example with a link in every email? Today only the member can remove them, and the first email says to ignore it if unwanted.
