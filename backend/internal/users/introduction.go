package users

import "strconv"

// IntroductionKind is the way one person is put in front of another. Every way
// a member is shown to someone they have not matched with, or have matched with
// only anonymously, is one kind here, and every kind has a row in
// introductionRules saying what the card keeps. A new kind that has no row is
// shown as nothing at all (see Introduce), and TestEveryIntroductionKindHasARule
// fails until the row is written.
type IntroductionKind int

const (
	// IntroNearby is a member found by browsing: the feed, search, a profile
	// opened by its reference. The card is exactly what Project produced.
	IntroNearby IntroductionKind = iota
	// IntroRandomPairing is the partner in a Random pairing.
	IntroRandomPairing
	// IntroOtherGroupMember is a member of a group the viewer is not in.
	IntroOtherGroupMember
	// IntroDailyPicks is a member chosen for the viewer for one day.
	IntroDailyPicks
)

// PickAliasPrefix starts the stand-in reference a daily pick is given. The alias
// names the pick, not the profile.
const PickAliasPrefix = "pick:"

// Introduction says how, and in what context, a member is being shown.
type Introduction struct {
	Kind IntroductionKind
	// Scope names the context the stand-in reference belongs to: the pairing's
	// match id, or the group's id. A reference is only meaningful inside it.
	Scope string
	// N is the member's position in the group, for IntroOtherGroupMember.
	N int
	// ViewerTags are the viewer's own interests, for kinds that show only what
	// the two people share.
	ViewerTags []string
}

// introRule is the policy for one kind of introduction. A card that is already
// shown in full (both people revealed, or an open profile) is never changed by
// any rule; a rule applies only to an anonymous card.
type introRule struct {
	// keep leaves the anonymous card exactly as Project built it.
	keep bool
	// ref is the stand-in reference. It must not be, or be derivable from, the
	// member's own reference.
	ref func(in Introduction) string
	// tags is the list of interests the card carries.
	tags func(theirs []string, in Introduction) []string
}

var introductionRules = map[IntroductionKind]introRule{
	// Nothing is hidden beyond what Project already left out.
	IntroNearby: {keep: true},

	// The reference is replaced by the pairing's alias, because a profile's own
	// reference is the same value in the nearby feed, in a match and in the hotel
	// feed, and handing it out for a stranger from the random queue would let
	// anyone compare it with the anonymous cards around them. The card keeps
	// only the interests the two people share (something to talk about, and
	// nothing about the stranger that the viewer did not already have in
	// common). Intro, status, distance, lifestyle answers, quiz percentage and
	// badges are all dropped: any of them, set beside the same fields on a
	// nearby card, would re-identify the stranger without needing the
	// reference. The card is per viewer: the same stranger shows two different
	// people two different tag lists.
	IntroRandomPairing: {
		ref:  func(in Introduction) string { return PairingAliasPrefix + in.Scope },
		tags: func(theirs []string, in Introduction) []string { return sharedTags(theirs, in.ViewerTags) },
	},

	// An anonymous member of a group the viewer is not in is "Anonymous", by an
	// alias scoped to that group, with nothing that could find their nearby
	// card. Members of the viewer's own group keep their cards.
	IntroOtherGroupMember: {
		ref:  func(in Introduction) string { return "member:" + in.Scope + ":" + strconv.Itoa(in.N) },
		tags: func([]string, Introduction) []string { return []string{} },
	},

	// A daily pick is a stranger chosen for the viewer, so it is shown the way a
	// Random pairing partner is: by an alias that names the pick (scoped to this
	// viewer and this day), never the profile's own reference, and with only the
	// interests the two share. Those shared interests are why the member was
	// picked, so showing them gives the viewer a reason to say hello and nothing
	// that finds the person's nearby card.
	IntroDailyPicks: {
		ref:  func(in Introduction) string { return PickAliasPrefix + in.Scope },
		tags: func(theirs []string, in Introduction) []string { return sharedTags(theirs, in.ViewerTags) },
	},
}

// Introduce is how a member is shown to a viewer: the one place a card for an
// introduction is made. c is the card Project built for this viewer.
//
// An anonymous card is rebuilt from nothing but the rule's reference, the
// member's mode and the rule's tags, so a field added to PublicProfile later
// cannot reach a card that did not ask for it. A kind with no rule gets a card
// with no reference and no tags.
func Introduce(c PublicProfile, in Introduction) PublicProfile {
	if !c.Anonymous {
		return c
	}
	rule, ok := introductionRules[in.Kind]
	if !ok {
		return PublicProfile{Anonymous: true, Mode: c.Mode, Tags: []string{}}
	}
	if rule.keep {
		return c
	}
	return PublicProfile{
		Ref:       rule.ref(in),
		Anonymous: true,
		Mode:      c.Mode,
		Tags:      rule.tags(c.Tags, in),
	}
}
