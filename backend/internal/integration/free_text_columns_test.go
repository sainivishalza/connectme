package integration

import (
	"context"
	"fmt"
	"math/rand"
	"net/url"
	"os"
	"sort"
	"strings"
	"testing"
	"time"
)

// The column test. Every text column in the schema must be accounted for, so a
// new column cannot reach a member or an outsider without someone deciding
// whether it needs screening.
//
//   - screened: the column holds text a member types that someone else can see.
//     The registry names the route and field that writes it, and this test
//     proves it by writing through that route as a member: text written while
//     screening cannot run is refused (503 moderation_unavailable) and not
//     stored, blocked text is refused (422) and not stored, and clean text is
//     accepted and stored (so the probe is not passing vacuously).
//   - exempt: no member text can get in, or only staff read it. Each entry says
//     why, and names the route or the code that constrains the value.
//   - archived: the table belongs to a removed feature with no reachable writer.
//     The entry says what must be true before the feature comes back.
//
// A column whose values a CHECK constraint lists is exempt automatically.
//
// The registry label is a claim; only the behavioural test is proof. A column
// labelled screened whose probe fails is not screened, whatever the label says.
//
// This test fails, and never skips, when the databases are not configured: a
// silent skip on a safety gate is worse than no test.

type proof struct{ probe, field string }

type colRule struct {
	screened *proof
	exempt   string
	archived string
}

func screened(probe, field string) colRule { return colRule{screened: &proof{probe, field}} }
func exempt(reason string) colRule         { return colRule{exempt: reason} }
func archived(trigger string) colRule      { return colRule{archived: trigger} }

const (
	liveTrigger    = "removed from launch (decision 268); re-enabling live or audio needs a new decision and this column screened, with a behavioural test, before any member can reach it"
	removedTrigger = "removed feature (decision 245): the table is kept, and no code writes it; bringing the feature back needs a new decision and this column classified again"
)

// textColumns is the registry. A key is "table.column", or "table.*" for every
// text column of a table.
var textColumns = map[string]colRule{
	// ---- member text that others can see: proven by the probes below ----
	"profiles.bio":                  screened("profile", "bio"),
	"profiles.display_name":         screened("profile", "display_name"),
	"profiles.intro":                screened("profile", "intro"),
	"profiles.mood":                 screened("profile", "mood"),
	"profile_details.hometown":      screened("details", "hometown"),
	"profile_details.job_title":     screened("details", "job_title"),
	"profile_prompts.answer":        screened("prompts", "answer"),
	"profile_chapters.title":        screened("chapter", "title"),
	"profile_chapters.body":         screened("chapter", "body"),
	"posts.body":                    screened("post", "body"),
	"post_comments.body":            screened("comment", "body"),
	"videos.caption":                screened("video", "caption"),
	"video_comments.body":           screened("videocomment", "body"),
	"forum_threads.title":           screened("thread", "title"),
	"forum_threads.body":            screened("thread", "body"),
	"forum_replies.body":            screened("reply", "body"),
	"communities.name":              screened("community", "name"),
	"communities.description":       screened("community", "description"),
	"communities.tag":               screened("community", "tag"),
	"groups.name":                   screened("group", "name"),
	"groups.description":            screened("group", "description"),
	"groups.activity_label":         screened("group", "activity_label"),
	"blocked_contacts.contact_hash": exempt("a SHA-256 the server computes; nobody reads it"),
	"blocked_contacts.hint":         exempt("a masked form the server computes, shown only to its owner"),
	"swipes.comment":                screened("swipe", "comment"),
	"hotel_board_posts.message":     screened("board", "message"),
	"masked_answers.body":           screened("masked", "text"),
	"sponsor_placements.headline":   screened("sponsor", "headline"),
	"sponsor_placements.advertiser": screened("sponsor", "advertiser"),
	"sponsor_placements.body":       screened("sponsor", "body"),
	"trusted_contacts.name":         screened("contact", "name"),
	"date_plans.place":              screened("plan", "place"),
	"group_dates.venue":             screened("groupdate", "venue"),
	"group_dates.address":           screened("groupdate", "address"),

	// ---- no member text, or only staff read it ----
	"date_plans.who":                 exempt("the match partner's profiles.display_name, copied by safety.CreatePlan. It was screened at write time: users/service.go:100 (VetText, kind name) runs before the value is stored, and that profile update is the only code that writes profiles.display_name (registration inserts only user_id). It is copied only when the partner is shown in full"),
	"analytics_events.*":             exempt("event name, item and source are checked against fixed lists before they are stored (analytics.Check, analytics/analytics.go)"),
	"appeals.message":                exempt("staff-only: written by POST /moderation/appeals and read only in the staff appeals queue (GET /moderation/appeals); never shown to another member"),
	"appeals.decision_note":          exempt("staff-authored: written by POST /moderation/appeals/{id}/decide, which only staff can call"),
	"auth_audit_log.*":               exempt("fixed event names and a coarse network written by authaudit.Record; the record has no free-text field by design (CLAUDE.md rule 14)"),
	"billing_customers.*":            exempt("Stripe customer identifier set from the signed Stripe webhook"),
	"coin_ledger.*":                  exempt("reason and reference written by the wallet and payments code from fixed values and Stripe identifiers"),
	"compat_answers.qid":             exempt("question id taken from the question bank"),
	"csam_hits.*":                    exempt("provider references and the counsel reference written by the server or by an admin (POST /moderation/csam-hits/{id}/release-hold needs the csam:view permission); no member text"),
	"feature_flags.key":              exempt("a switch name checked against the feature registry before it is stored (featureflags.Routes)"),
	"forum_threads.board":            exempt("the slug of a board that must exist in forum_boards (checked in forums/service.go before the thread is written)"),
	"forum_boards.*":                 exempt("staff-created: POST /forums/boards needs the manage-hotels permission (forums.Routes)"),
	"gift_catalog.*":                 exempt("seeded catalogue; no code writes it"),
	"gifts_sent.*":                   exempt("gift_id comes from the catalogue; request_id is a client idempotency key that is never shown to anyone"),
	"group_key_envelopes.ciphertext": exempt("end-to-end key material the server cannot read"),
	"group_polls.salt":               exempt("server-generated random value (migration 079); never sent to a client"),
	"group_td.prompt":                exempt("copied from the curated prompt bank (games.Prompt)"),
	"td_games.prompt":                exempt("copied from the curated prompt bank (games.Prompt)"),
	"hotels.*":                       exempt("staff-created: POST /geo/hotels needs the manage-hotels permission (geo.Routes)"),
	"id_checks.*":                    exempt("storage keys and a staff reason code; written by the ID check flow and its staff review, never shown to other members"),
	"investments.reference":          exempt("generated in SQL ('INV-' plus eight hex digits, investors/service.go); not typed by the member"),
	"key_bundles.*":                  exempt("end-to-end key material the server cannot read"),
	"masked_answers.kind":            exempt("truth or dare, set by the game"),
	"masked_answers.prompt":          exempt("copied from the curated prompt bank"),
	"masked_members.alias":           exempt("made-up name chosen by the server (games/masked.go)"),
	"one_time_prekeys.public_key":    exempt("end-to-end key material the server cannot read"),
	"open_checkouts.session_id":      exempt("Stripe Checkout session identifier returned by Stripe"),
	"retention_runs.*":               exempt("written only by the retention job (retention/ledger.go): a fixed subject name from the code and a database error message cut to 200 characters; no route reads it and it holds no row content or member identifier"),
	"payments.*":                     exempt("Stripe identifiers and status written from the signed Stripe webhook"),
	"posts.alias":                    exempt("made-up name chosen by the server (social/service.go)"),
	"profile_prompts.prompt_key":     exempt("checked against the fixed prompt list (users.promptText) before it is stored"),
	"profiles.voice_mime":            exempt("set by the server from the validated voice upload, not from the request"),
	"push_devices.token":             exempt("device token supplied by the phone's push service"),
	"quiz_sessions.set_id":           exempt("identifier of a question set from the bank"),
	"reports.details":                exempt("the reporter's note; read only through the staff report queue (moderation/service.go:205, moderation/staff.go:273) and never returned to the reported member"),
	"reports.reason":                 exempt("checked against the fixed list of reasons before it is stored (moderation.reasons)"),
	"reports.ref_kind":               exempt("fixed kind written by the report routes"),
	"spatial_ref_sys.*":              exempt("PostGIS coordinate-system reference data loaded by the extension; no code writes it"),
	"sponsor_placements.link_url":    exempt("checked by sponsors.validLink: a plain https address only; the placement itself is created by an admin"),
	"staff_audit_log.*":              exempt("action names and the actor's role written by the server (CLAUDE.md rule 14)"),
	"stripe_events.id":               exempt("Stripe event identifier recorded from the signed webhook for idempotency"),
	"subscriptions.*":                exempt("Stripe identifiers and status written from the signed Stripe webhook"),
	"trusted_contacts.email":         exempt("a validated email address (mail.ParseAddress, safety/service.go); used only to reach that person"),
	"trusted_contacts.phone":         exempt("a validated phone number confirmed by a code (safety/sms.go); used only to reach that person"),
	"users.*":                        exempt("email address, password hash and phone number, each validated; credentials, not shown to other members"),
	"videos.scan_note":               exempt("written by the video scanner path, not by the member"),
	"videos.scanner":                 exempt("name of the scanner that ran, written by the server"),
	"videos.sound_id":                exempt("identifier of one of the built-in sounds, checked against the list"),

	// ---- removed features: no reachable writer ----
	"live_rooms.*":      archived(liveTrigger + " (live_rooms.title is not screened today)"),
	"live_events.*":     archived(liveTrigger),
	"live_gifts.*":      archived(liveTrigger),
	"live_polls.*":      archived(liveTrigger),
	"audio_rooms.*":     archived(liveTrigger),
	"audio_members.*":   archived(liveTrigger),
	"bookings.*":        archived(removedTrigger),
	"events.*":          archived(removedTrigger),
	"event_messages.*":  archived(removedTrigger),
	"host_payouts.*":    archived(removedTrigger),
	"partner_payouts.*": archived(removedTrigger),
	"partners.*":        archived(removedTrigger),
}

type attemptFn func(field, text string) (int, []byte)

var probes = map[string]func(e *env) attemptFn{
	"profile": func(e *env) attemptFn {
		u := e.user("Probe Profile")
		return func(f, text string) (int, []byte) { return e.call("PATCH", "/users/me", map[string]string{f: text}, u) }
	},
	"details": func(e *env) attemptFn {
		u := e.user("Probe Details")
		return func(f, text string) (int, []byte) {
			return e.call("PUT", "/users/me/details", map[string]string{f: text}, u)
		}
	},
	"prompts": func(e *env) attemptFn {
		u := e.user("Probe Prompts")
		return func(f, text string) (int, []byte) {
			return e.call("PUT", "/users/me/prompts", map[string]any{"prompts": []map[string]string{{"key": "perfect_sunday", "answer": text}}}, u)
		}
	},
	"chapter": func(e *env) attemptFn {
		u := e.user("Probe Chapters")
		return func(f, text string) (int, []byte) {
			ch := map[string]string{"title": "Probe title", "body": "Probe body text here"}
			ch[f] = text
			return e.call("PUT", "/chapters/me", map[string]any{"chapters": []map[string]string{ch}}, u)
		}
	},
	"post": func(e *env) attemptFn {
		lat, lng := randomBase()
		u := e.located("Probe Poster", lat, lng)
		return func(f, text string) (int, []byte) {
			return e.call("POST", "/social/posts", map[string]string{"kind": "moment", "body": text}, u)
		}
	},
	"comment": func(e *env) attemptFn {
		lat, lng := randomBase()
		u := e.located("Probe Commenter", lat, lng)
		c, b := e.call("POST", "/social/posts", map[string]string{"kind": "moment", "body": "A post to comment on"}, u)
		if c != 201 {
			e.t.Fatalf("comment probe: could not create the post: %d %s", c, b)
		}
		id := between(string(b), `"id":"`, `"`)
		return func(f, text string) (int, []byte) {
			return e.call("POST", "/social/posts/"+id+"/comments", map[string]string{"body": text}, u)
		}
	},
	"video": func(e *env) attemptFn {
		u := e.user("Probe Clips")
		return func(f, text string) (int, []byte) {
			data := append(fakeMP4(6, 0), []byte(fmt.Sprint(rand.Int63()))...)
			return e.raw("POST", "/videos/?kind=short&caption="+url.QueryEscape(text), data, u)
		}
	},
	"videocomment": func(e *env) attemptFn {
		u := e.user("Probe Clip Commenter")
		c, b := e.raw("POST", "/videos/?kind=short&caption=Probe", append(fakeMP4(6, 0), []byte(fmt.Sprint(rand.Int63()))...), u)
		if c != 201 {
			e.t.Fatalf("videocomment probe: could not upload the clip: %d %s", c, b)
		}
		id := between(string(b), `"id":"`, `"`)
		return func(f, text string) (int, []byte) {
			return e.call("POST", "/videos/"+id+"/comments", map[string]string{"body": text}, u)
		}
	},
	"thread": func(e *env) attemptFn {
		board, u := e.board(), e.user("Probe Thread")
		return func(f, text string) (int, []byte) {
			body := map[string]string{"title": "A probe title", "body": "A probe body of some length"}
			body[f] = text
			return e.call("POST", "/forums/boards/"+board+"/threads", body, u)
		}
	},
	"reply": func(e *env) attemptFn {
		board, u := e.board(), e.user("Probe Reply")
		c, b := e.call("POST", "/forums/boards/"+board+"/threads", map[string]string{"title": "A probe title", "body": "A probe body of some length"}, u)
		if c != 201 {
			e.t.Fatalf("reply probe: could not create the thread: %d %s", c, b)
		}
		id := between(string(b), `"id":"`, `"`)
		return func(f, text string) (int, []byte) {
			return e.call("POST", "/forums/threads/"+id+"/replies", map[string]string{"body": text}, u)
		}
	},
	"community": func(e *env) attemptFn {
		lat, lng := randomBase()
		u := e.located("Probe Community", lat, lng)
		return func(f, text string) (int, []byte) {
			body := map[string]any{"name": fmt.Sprintf("Club %d", rand.Int63()), "description": "A probe club", "tag": "probe", "radius_km": 5}
			body[f] = text
			return e.call("POST", "/communities", body, u)
		}
	},
	"group": func(e *env) attemptFn {
		lat, lng := randomBase()
		u := e.located("Probe Group", lat, lng)
		return func(f, text string) (int, []byte) {
			body := map[string]any{"name": fmt.Sprintf("Crew %d", rand.Int63()), "type": "double", "activity": "custom", "activity_label": "hiking", "description": "A probe crew"}
			body[f] = text
			return e.call("POST", "/groups", body, u)
		}
	},
	"swipe": func(e *env) attemptFn {
		a, b := e.user("Probe Liker"), e.user("Probe Liked")
		return func(f, text string) (int, []byte) {
			c, body := e.likeWith(a, b, "like", text)
			return c, []byte(body)
		}
	},
	"board": func(e *env) attemptFn {
		lat, lng := randomBase()
		hotelID := e.hotel(lat, lng)
		u := e.user("Probe Guest")
		e.locate(u, lat, lng)
		if c, b := e.call("POST", "/geo/checkin", map[string]string{"hotel_id": hotelID}, u); c >= 300 {
			e.t.Fatalf("board probe: check-in failed: %d %s", c, b)
		}
		return func(f, text string) (int, []byte) {
			return e.call("POST", "/geo/hotels/"+hotelID+"/board", map[string]string{"message": text}, u)
		}
	},
	"masked": func(e *env) attemptFn {
		e.exec(`DELETE FROM masked_waiting`)
		p := []string{e.user("Probe Masked A"), e.user("Probe Masked B"), e.user("Probe Masked C"), e.user("Probe Masked D")}
		for _, u := range p[:3] {
			e.call("POST", "/games/masked/join", nil, u)
		}
		e.exec(`UPDATE masked_waiting SET created_at = NOW() - INTERVAL '30 seconds'`)
		e.call("POST", "/games/masked/join", nil, p[3])
		_, b := e.call("GET", "/games/masked/status", nil, p[0])
		room := between(string(b), `"room_id":"`, `"`)
		if room == "" {
			e.t.Fatalf("masked probe: not seated: %s", b)
		}
		return func(f, text string) (int, []byte) {
			// Put the game in the state where p[0] has a prompt to answer.
			e.exec(`INSERT INTO group_td (room_id, play_order, turn_user, phase, kind, prompt) VALUES ($2::uuid, ARRAY[$1::uuid], $1::uuid, 'answer', 'truth', 'A probe prompt') ON CONFLICT (room_id) DO UPDATE SET phase='answer', kind='truth', prompt='A probe prompt', turn_user=$1::uuid`, p[0], room)
			return e.call("POST", "/games/masked/rooms/"+room+"/finish", map[string]string{f: text}, p[0])
		}
	},
	"sponsor": func(e *env) attemptFn {
		return func(f, text string) (int, []byte) {
			headline, extra := "A probe headline", map[string]any{}
			if f == "headline" {
				headline = text
			} else {
				extra[f] = text
			}
			c, body := e.newPlacement(0, 0, 0, headline, extra)
			return c, []byte(body)
		}
	},
	"contact": func(e *env) attemptFn {
		u := e.user("Probe Safe")
		return func(f, text string) (int, []byte) {
			return e.call("POST", "/safety/contacts", map[string]string{"name": text, "email": fmt.Sprintf("probe%d@example.org", rand.Int63())}, u)
		}
	},
	"plan": func(e *env) attemptFn {
		u := e.user("Probe Planner")
		if c, b := e.call("POST", "/safety/contacts", map[string]string{"name": "Probe contact", "email": fmt.Sprintf("probe%d@example.org", rand.Int63())}, u); c != 201 {
			e.t.Fatalf("plan probe: contact: %d %s", c, b)
		}
		e.exec(`UPDATE trusted_contacts SET confirmed_at=NOW() WHERE user_id=$1`, u)
		var contact string
		if err := e.db.QueryRow(context.Background(), `SELECT id::text FROM trusted_contacts WHERE user_id=$1`, u).Scan(&contact); err != nil {
			e.t.Fatal(err)
		}
		return func(f, text string) (int, []byte) {
			return e.call("POST", "/safety/plans", map[string]any{"contact_id": contact, "place": text,
				"meet_at": time.Now().Add(3 * time.Hour).UTC().Format(time.RFC3339), "checkin_after_min": 120}, u)
		}
	},
	"groupdate": func(e *env) attemptFn {
		lat, lng := randomBase()
		a1, a2, ga := e.double(lat, lng, "dinner")
		b1, b2, gb := e.double(lat+0.001, lng+0.001, "dinner")
		e.groupMatch(ga, gb, a1)
		e.groupMatch(gb, ga, b1)
		e.groupMatch(ga, gb, a2)
		_, r := e.groupMatch(gb, ga, b2)
		if !r.Matched {
			e.t.Fatal("groupdate probe: groups did not match")
		}
		return func(f, text string) (int, []byte) {
			body := map[string]any{"group_match_id": r.GroupMatchID, "venue": "A probe venue", "address": "1 Probe Street",
				"starts_at": time.Now().Add(48 * time.Hour).UTC().Format(time.RFC3339)}
			body[f] = text
			return e.call("POST", "/groups/"+ga+"/schedule", body, a1)
		}
	},
}

func lookupRule(key string) (colRule, string, bool) {
	if r, ok := textColumns[key]; ok {
		return r, key, true
	}
	table := key[:strings.Index(key, ".")]
	if r, ok := textColumns[table+".*"]; ok {
		return r, table + ".*", true
	}
	return colRule{}, "", false
}

const claim = "the registry label is a claim; only the behavioural test is proof"

func TestEveryTextColumnIsAccountedForAndScreenedTextIsProven(t *testing.T) {
	if os.Getenv("TEST_POSTGRES_URL") == "" || os.Getenv("TEST_REDIS_URL") == "" {
		t.Fatal("TEST_POSTGRES_URL and TEST_REDIS_URL must be set: this test must never be skipped")
	}
	e := setup(t)
	st := e.withAI() // real screening: the stand-in AI service blocks "BADWORD"
	ctx := context.Background()

	// ---- the catalogue ----
	rows, err := e.db.Query(ctx, `
		SELECT c.table_name || '.' || c.column_name,
		       EXISTS (SELECT 1 FROM pg_constraint k JOIN pg_class r ON r.oid=k.conrelid
		                WHERE k.contype='c' AND r.relname=c.table_name
		                  AND pg_get_constraintdef(k.oid) ~ ('\m' || c.column_name || '\M')
		                  AND pg_get_constraintdef(k.oid) ~* '(IN \(|ANY \()')
		  FROM information_schema.columns c
		  JOIN information_schema.tables t ON t.table_schema=c.table_schema AND t.table_name=c.table_name AND t.table_type='BASE TABLE'
		 WHERE c.table_schema='public' AND c.data_type IN ('text','character varying') AND c.table_name <> 'schema_migrations'
		 ORDER BY 1`)
	if err != nil {
		t.Fatal(err)
	}
	var cols []string
	enums := 0
	for rows.Next() {
		var key string
		var enum bool
		if err := rows.Scan(&key, &enum); err != nil {
			t.Fatal(err)
		}
		if enum {
			enums++
			continue
		}
		cols = append(cols, key)
	}
	rows.Close()

	// ---- every column has a rule, and every rule has a column ----
	used := map[string]bool{}
	byProof := map[proof][]string{}
	var archivedCols []string
	counts := map[string]int{}
	for _, key := range cols {
		rule, rk, ok := lookupRule(key)
		if !ok {
			t.Errorf("%s: the text column has no entry in the registry (textColumns): decide whether anyone but its author can read it and whether it needs screening", key)
			continue
		}
		used[rk] = true
		switch {
		case rule.screened != nil:
			counts["screened"]++
			byProof[*rule.screened] = append(byProof[*rule.screened], key)
			if _, ok := probes[rule.screened.probe]; !ok {
				t.Errorf("%s: labelled screened, but there is no probe %q: %s", key, rule.screened.probe, claim)
			}
		case rule.exempt != "":
			counts["exempt"]++
			if len(rule.exempt) < 25 {
				t.Errorf("%s: an exemption must say why, in a sentence that can be checked: %q", key, rule.exempt)
			}
		case rule.archived != "":
			counts["archived"]++
			archivedCols = append(archivedCols, key)
		default:
			t.Errorf("%s: the registry entry is empty", key)
		}
	}
	var stale []string
	for k := range textColumns {
		if !used[k] {
			stale = append(stale, k)
		}
	}
	sort.Strings(stale)
	for _, k := range stale {
		t.Errorf("registry entry %s matches no text column: remove it, or the column moved", k)
	}

	// ---- screened columns: prove them by writing through the route ----
	proofs := make([]proof, 0, len(byProof))
	for p := range byProof {
		proofs = append(proofs, p)
	}
	sort.Slice(proofs, func(i, j int) bool {
		if proofs[i].probe != proofs[j].probe {
			return proofs[i].probe < proofs[j].probe
		}
		return proofs[i].field < proofs[j].field
	})
	for _, p := range proofs {
		mk, ok := probes[p.probe]
		if !ok {
			continue
		}
		cols := byProof[p]
		t.Run(p.probe+"/"+p.field, func(t *testing.T) {
			e.t = t
			attempt := mk(e)
			stored := func(tag string) int {
				n := 0
				for _, key := range cols {
					dot := strings.Index(key, ".")
					n += e.count(fmt.Sprintf(`SELECT COUNT(*) FROM %s WHERE %s LIKE '%%'||$1||'%%'`, key[:dot], key[dot+1:]), tag)
				}
				return n
			}
			fail := func(format string, args ...any) {
				t.Helper()
				t.Errorf("%s (%s): "+format+" -- %s", append(append([]any{p.probe, p.field}, args...), claim)...)
			}

			// 1. screening that cannot run refuses the write and stores nothing.
			tag := fmt.Sprintf("%08x", rand.Uint32())
			e.breakAI(st, true)
			c, b := attempt(p.field, "Fine "+tag+" words")
			e.breakAI(st, false)
			if c != 503 || !strings.Contains(string(b), "moderation_unavailable") {
				fail("while screening was down the write was not refused with 503 moderation_unavailable: %d %s", c, b)
			}
			if n := stored(tag); n != 0 {
				fail("text written while screening was down was stored (%d rows)", n)
			}

			// 2. blocked text is refused and not stored.
			tag = fmt.Sprintf("%08x", rand.Uint32())
			c, b = attempt(p.field, "BADWORD "+tag)
			if c != 422 {
				fail("blocked text was not refused with 422: %d %s", c, b)
			}
			if n := stored(tag); n != 0 {
				fail("blocked text was stored (%d rows)", n)
			}

			// 3. clean text is accepted and stored, so the probe reaches the write.
			tag = fmt.Sprintf("%08x", rand.Uint32())
			c, b = attempt(p.field, "Fine "+tag+" words")
			if c < 200 || c > 299 {
				fail("the control write of clean text was refused (%d %s): the probe does not reach the write, so it proves nothing", c, b)
			} else if n := stored(tag); n == 0 {
				fail("the control write of clean text succeeded but no row holds it: the probe checks the wrong column")
			}
		})
	}
	e.t = t

	// ---- archived: unreachable on the server that ships ----
	if e.deps.Cfg.EnableLiveStreams {
		t.Errorf("the default test server has live streams on: archived columns would be reachable")
	}
	member := e.user("Probe Member")
	for _, path := range []string{"/live/rooms", "/audio/rooms"} {
		if c, _ := e.call("GET", path, nil, member); c != 404 {
			t.Errorf("GET %s answered %d: live streams and audio rooms must not be mounted (decision 268)", path, c)
		}
	}
	for _, key := range archivedCols {
		rule, _, _ := lookupRule(key)
		t.Logf("archived  %-32s %s", key, rule.archived)
	}

	t.Logf("%d text columns: %d screened, %d exempt, %d archived; %d more are limited to a CHECK-listed set of values",
		len(cols), counts["screened"], counts["exempt"], counts["archived"], enums)
}
