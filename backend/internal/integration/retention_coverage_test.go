package integration

import (
	"context"
	"fmt"
	"sort"
	"strings"
	"testing"

	"connectme/internal/server"

	"go.mongodb.org/mongo-driver/v2/bson"
)

// The retention coverage test. Every table in the schema, and every chat
// collection, must say what happens to its rows, so a new table cannot arrive
// holding personal data with nobody having decided how long it is kept. It is the
// partner of the retention registry (internal/retention): a table is either
// deleted by age by a registered subject, or has another stated fate.
//
// A label is a claim, so the ones that can be checked are checked against the
// live schema: "goes with the account" must be a real foreign key to users that
// cascades; "goes with its parent" a real cascading foreign key to that parent;
// "survives the account, unlinked" a real ON DELETE SET NULL; and "deleted by
// age" must name a registered subject.
//
//   retained(subject)  rows are deleted by age by that retention subject
//   with(parent)       rows go with their parent row (ON DELETE CASCADE)
//   account(why)       member data kept while the account exists; erased with it
//   erased(why)        outlives the account on purpose, with the member link cleared
//   operational(how)   short-lived working state that the feature itself removes
//   reference(what)    no member data: catalogue, configuration or staff content
//   kept(why)          kept on purpose, with the reason
//   removedFeature(why)      a feature removed from launch; its data is not created
//   open(question)     no period has been decided; the owner's question, listed
//
// Like the column test, it fails (never skips) without the databases.

type fate int

const (
	fRetained fate = iota
	fWith
	fAccount
	fErased
	fOperational
	fReference
	fKept
	fArchived
	fOpen
)

type tableRule struct {
	fate fate
	ref  string // the subject, or the parent table
	note string
}

func retained(subject string) tableRule { return tableRule{fate: fRetained, ref: subject} }
func partlyRetained(subject, note string) tableRule {
	return tableRule{fate: fRetained, ref: subject, note: note}
}
func with(parent string) tableRule        { return tableRule{fate: fWith, ref: parent} }
func account(why string) tableRule        { return tableRule{fate: fAccount, note: why} }
func erased(why string) tableRule         { return tableRule{fate: fErased, note: why} }
func operational(how string) tableRule    { return tableRule{fate: fOperational, note: how} }
func reference(what string) tableRule     { return tableRule{fate: fReference, note: what} }
func kept(why string) tableRule           { return tableRule{fate: fKept, note: why} }
func removedFeature(why string) tableRule { return tableRule{fate: fArchived, note: why} }
func openQuestion(q string) tableRule     { return tableRule{fate: fOpen, note: q} }

const removed = "live streams and audio rooms stay removed from launch (decision 268), so nothing creates this data; if the feature returns, it needs a retention rule first"

// tableRules is the registry: every table in the public schema.
var tableRules = map[string]tableRule{
	// ---- deleted by age, by a retention subject ----
	"analytics_events": retained("analytics_events"),
	"auth_audit_log":   retained("auth_audit_log"),
	"stripe_events":    retained("stripe_events"),
	"email_tokens":     retained("email_tokens"),
	"open_checkouts":   retained("open_checkouts"),
	"daily_pick_runs":  retained("daily_pick_runs"),
	"profile_visits":   retained("profile_visits"),
	"path_points":      retained("path_points"),
	"retention_runs":   retained("retention_runs"),
	"push_devices":     retained("push_devices"),
	"posts":            retained("post_expiry"),
	"masked_rooms":     retained("masked_rooms"),
	"hotel_checkins":   retained("hotel_checkins"),
	"hotel_drinks":     partlyRetained("hotel_checkins", "a drink record outlives its stay for 30 days so it can still be reported, unless an open report holds it"),
	"id_checks":        partlyRetained("id_check_images", "the images are deleted once the check is decided; the decision record stays with the account"),

	// ---- goes with its parent ----
	"daily_picks":              with("daily_pick_runs"),
	"post_comments":            with("posts"),
	"post_likes":               with("posts"),
	"missed_claims":            with("posts"),
	"masked_members":           with("masked_rooms"),
	"masked_answers":           with("masked_rooms"),
	"hotel_board_posts":        with("hotel_checkins"),
	"event_rsvps":              with("hotel_checkins"),
	"gifts_sent":               with("hotel_checkins"),
	"group_dates":              with("group_matches"),
	"group_date_confirmations": with("group_dates"),
	"group_date_logistics":     with("group_dates"),
	"group_date_plans":         with("group_dates"),
	"group_invites":            with("groups"),
	"group_key_envelopes":      with("group_matches"),
	"group_match_consents":     with("groups"),
	"group_matches":            with("groups"),
	"group_members":            with("groups"),
	"group_polls":              with("group_matches"),
	"group_poll_votes":         with("group_polls"),
	"prekey_fetches":           with("matches"),
	"group_prekey_fetches":     with("group_matches"),
	"match_nudges":             with("matches"),
	"quiz_sessions":            with("matches"),
	"quiz_answers":             with("quiz_sessions"),
	"reveal_consents":          with("matches"),
	"td_games":                 with("matches"),
	"voice_consents":           with("matches"),

	// ---- member data, kept while the account exists, erased with it ----
	"path_optins":       account("a member's choice to use Crossed paths; having no row means nothing about them is stored"),
	"appeals":           account("a member's appeal of a moderation decision, read only by staff"),
	"billing_customers": account("the payment provider's customer id, so a returning payer is recognised"),
	"blocks":            account("who a member blocked; it has to last as long as the block"),
	"blocked_contacts":  account("contacts a member never wants to meet, as a hash and a masked hint"),
	"bookings":          account("a booking a member made with a hotel partner"),
	"boost_log":         account("when a member boosted their profile, for the daily and weekly limits"),
	"calls":             account("who called whom and for how long; goes with either member's account"),
	"coin_ledger":       account("every coin a member earned or spent, append-only; a member's balance is its sum"),
	"community_members": account("who belongs to a community"),
	"compat_answers":    account("a member's private quiz answers; only a rounded match percentage is ever shown"),
	"compat_changes":    account("how often a member changed quiz answers, for the change cap"),
	"date_plans":        account("a date plan shared with a trusted contact"),
	"event_messages":    account("messages in a partner event's chat"),
	"follows":           account("who follows whom, until either side unfollows or erases their account"),
	"forum_replies":     account("a member's forum reply"),
	"forum_threads":     account("a member's forum thread"),
	"key_bundles":       account("a member's public encryption keys"),
	"matches":           account("a match between two members; goes when either unmatches or erases their account, and a hotel match goes with the stay"),
	"one_time_prekeys":  account("encryption prekeys, each deleted when used"),
	"partner_managers":  account("which member manages a hotel partner"),
	"profile_chapters":  account("a member's profile chapters"),
	"profile_details":   account("a member's lifestyle answers"),
	"profile_prompts":   account("a member's prompt answers"),
	"profiles":          account("a member's profile: name, photos, bio, interests and mode"),
	"push_prefs":        account("which notifications a member wants"),
	"subscriptions":     account("a member's plan; the payment itself is in payments"),
	"swipes":            account("a member's likes and passes, so nobody is shown twice; a hotel swipe also goes with the stay"),
	"trusted_contacts":  account("the people a member chose to tell about a date"),
	"video_comments":    account("a comment on a short video"),
	"video_likes":       account("a like on a short video"),
	"videos":            account("a member's short video"),

	// ---- outlives the account on purpose, with the member link cleared ----
	"communities": erased("a community outlives its creator; the creator link is cleared"),
	"groups":      erased("a group outlives its creator; the creator link is cleared"),
	"payments":    erased("a financial record survives the member's erasure, unlinked"),
	"csam_hits":   erased("a legal hold: the hit record survives the member's erasure, unlinked, until counsel releases it (decisions 261 and 262)"),

	// ---- short-lived working state, removed by the feature itself ----
	"masked_waiting":   operational("a member waiting for a masked room; the matching code drops them after a short wait"),
	"random_waiting":   operational("a member waiting for a Random chat; the matching transaction drops entries older than the wait time"),
	"reveal_schedules": operational("a proposed reveal time; it lapses and the reveal job deletes it"),

	// ---- no member data ----
	"feature_flags":      reference("the admin switches; the user column only says who last changed one"),
	"forum_boards":       reference("boards staff created"),
	"gift_catalog":       reference("the gifts that can be sent"),
	"hotels":             reference("the hotels members can check in to"),
	"events":             reference("events a hotel partner publishes"),
	"partners":           reference("hotel partners; businesses, not members"),
	"schema_migrations":  reference("which migrations have run"),
	"spatial_ref_sys":    reference("PostGIS's table of coordinate systems"),
	"sponsor_placements": reference("adverts staff manage; the user column only says which staff member created one"),

	// ---- kept on purpose ----
	"users":             kept("the account itself; account erasure removes it and everything above that cascades from it"),
	"staff_audit_log":   kept("what staff did, append-only by trigger and never deleted, so staff actions can always be reviewed"),
	"banned_identities": kept("a hash of a banned member's email, kept so a banned person cannot simply sign up again"),
	"investments":       kept("the investor ledger of pledges and confirmations: business records, with no cascade by design"),
	"partner_payouts":   kept("what a hotel partner was paid: business records"),

	// ---- removed from launch ----
	"audio_members":       removedFeature(removed),
	"audio_rooms":         removedFeature(removed + "; the feature's own sweep deletes an ended room after 24 hours when it runs"),
	"live_cohosts":        removedFeature(removed),
	"live_events":         removedFeature(removed),
	"live_gifts":          removedFeature(removed),
	"live_poll_votes":     removedFeature(removed),
	"live_polls":          removedFeature(removed),
	"live_room_bans":      removedFeature(removed),
	"live_rooms":          removedFeature(removed + "; the feature's own sweep deletes an ended room after 24 hours when it runs"),
	"live_stage_requests": removedFeature(removed),
	"host_payouts":        removedFeature(removed),

	"reports":          kept("staff reports are kept: they are the record behind a ban, an appeal and a repeat-offender check, and some are legal evidence. No period is set; setting one is a decision for counsel, made by adding a retention subject in server.newRetention"),
	"erasure_requests": kept("proof that an erasure was requested and completed: the erased member's id (no name or email) and the dates, kept so the erasure promise can be shown. No period is set; setting one is a decision for counsel, made by adding a retention subject in server.newRetention"),
	"group_td":         retained("group_td"),
}

// mongoRules are the chat collections (MongoDB), which the schema query cannot see.
var mongoRules = map[string]tableRule{
	"chat_messages": retained("chat_messages"),
	"chat_media":    partlyRetained("chat_messages", "an attachment is deleted with its message, and one never attached after an hour"),
}

// openQuestions are the ones the owner has to decide; adding or removing one is a
// decision that shows up as a changed line here.
var openQuestions = []string{}

type fk struct{ parent, del string }

func schemaFacts(t *testing.T, e *env) (tables []string, fks map[string][]fk) {
	t.Helper()
	ctx := context.Background()
	rows, err := e.db.Query(ctx, `SELECT table_name FROM information_schema.tables WHERE table_schema='public' AND table_type='BASE TABLE' ORDER BY 1`)
	if err != nil {
		t.Fatal(err)
	}
	for rows.Next() {
		var n string
		if err := rows.Scan(&n); err != nil {
			t.Fatal(err)
		}
		tables = append(tables, n)
	}
	rows.Close()
	fks = map[string][]fk{}
	rows, err = e.db.Query(ctx, `SELECT c.conrelid::regclass::text, c.confrelid::regclass::text, c.confdeltype::text FROM pg_constraint c WHERE c.contype='f' AND c.connamespace='public'::regnamespace`)
	if err != nil {
		t.Fatal(err)
	}
	for rows.Next() {
		var child, parent, del string
		if err := rows.Scan(&child, &parent, &del); err != nil {
			t.Fatal(err)
		}
		fks[child] = append(fks[child], fk{parent, del})
	}
	rows.Close()
	return tables, fks
}

func hasFK(fks []fk, parent, del string) bool {
	for _, f := range fks {
		if f.parent == parent && f.del == del {
			return true
		}
	}
	return false
}

func subjectNames(e *env) map[string]bool {
	out := map[string]bool{}
	for _, s := range server.NewRetention(e.deps).Subjects() {
		out[s.Name] = true
	}
	return out
}

func TestEveryTableIsAccountedForInTheRetentionCoverage(t *testing.T) {
	e := setup(t)
	tables, fks := schemaFacts(t, e)
	subjects := subjectNames(e)

	have := map[string]bool{}
	for _, name := range tables {
		have[name] = true
		r, ok := tableRules[name]
		if !ok {
			t.Errorf("table %s has no entry in tableRules (retention_coverage_test.go): say how long its rows are kept, or what else happens to them", name)
			continue
		}
		switch r.fate {
		case fRetained:
			if !subjects[r.ref] {
				t.Errorf("%s says its rows are deleted by the retention subject %q, which is not registered", name, r.ref)
			}
		case fWith:
			if !hasFK(fks[name], r.ref, "c") {
				t.Errorf("%s says its rows go with %s, but it has no foreign key to %s with ON DELETE CASCADE", name, r.ref, r.ref)
			}
		case fAccount:
			if !hasFK(fks[name], "users", "c") {
				t.Errorf("%s says it is erased with the account, but it has no foreign key to users with ON DELETE CASCADE", name)
			}
		case fErased:
			if !hasFK(fks[name], "users", "n") {
				t.Errorf("%s says it outlives the account with the member link cleared, but it has no foreign key to users with ON DELETE SET NULL", name)
			}
		}
		if r.fate != fRetained && r.fate != fWith && len(strings.TrimSpace(r.note)) < 20 {
			t.Errorf("%s needs a reason of more than a few words", name)
		}
	}
	for name := range tableRules {
		if !have[name] {
			t.Errorf("tableRules has an entry for %s, which is not a table: remove it", name)
		}
	}
}

func TestEveryRetentionSubjectIsWhatSomeTableOrCollectionIsDeletedBy(t *testing.T) {
	e := setup(t)
	used := map[string]bool{}
	for _, r := range tableRules {
		if r.fate == fRetained {
			used[r.ref] = true
		}
	}
	for _, r := range mongoRules {
		if r.fate == fRetained {
			used[r.ref] = true
		}
	}
	for name := range subjectNames(e) {
		if !used[name] {
			t.Errorf("the retention subject %q deletes from no table or collection in the coverage: say which", name)
		}
	}
}

func TestEveryChatCollectionIsAccountedFor(t *testing.T) {
	e := setup(t)
	if e.deps.Mongo == nil {
		t.Fatal("chat storage is not configured: the retention coverage cannot check the chat collections (set TEST_MONGO_URL)")
	}
	names, err := e.deps.Mongo.DB.ListCollectionNames(context.Background(), bson.M{})
	if err != nil {
		t.Fatal(err)
	}
	subjects := subjectNames(e)
	for _, n := range names {
		r, ok := mongoRules[n]
		if !ok {
			t.Errorf("the chat collection %s has no entry in mongoRules: say how long its documents are kept", n)
			continue
		}
		if r.fate == fRetained && !subjects[r.ref] {
			t.Errorf("%s is deleted by %q, which is not registered", n, r.ref)
		}
	}
}

// The open questions are the owner's to decide, so they are named here and
// reported on every run. Deciding one removes it from this list; a new one is a
// new line.
func TestTheOpenRetentionQuestionsAreTheKnownOnes(t *testing.T) {
	var got []string
	for name, r := range tableRules {
		if r.fate == fOpen {
			got = append(got, name)
			t.Logf("OPEN: %s: %s", name, r.note)
		}
	}
	sort.Strings(got)
	if fmt.Sprint(got) != fmt.Sprint(openQuestions) {
		t.Errorf("open retention questions are %v, the known list is %v: a new question has to be added to openQuestions on purpose, and a decided one removed", got, openQuestions)
	}
}
