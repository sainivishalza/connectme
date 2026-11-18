package integration

import (
	"context"
	"fmt"
	"math/rand"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"testing"
	"time"

	"connectme/internal/retention"
	"connectme/internal/server"

	"github.com/google/uuid"
	"go.mongodb.org/mongo-driver/v2/bson"
)

// The jobs that delete old records are subjects of one registry, run by one
// scheduler. These tests hold that together: the server registers exactly the
// subjects it should, with the cadence and the metrics name each had before; the
// alerts still see the jobs they watch; no package starts a cleanup ticker of its
// own; and each subject deletes what its job deleted.

type subjectWant struct {
	name  string
	every time.Duration
	job   string
}

func TestTheServerRegistersEverySubjectItRuns(t *testing.T) {
	e := setup(t)
	reg := server.NewRetention(e.deps)

	want := []subjectWant{
		{"auth_audit_log", 6 * time.Hour, "retention"},
		{"analytics_events", 6 * time.Hour, "retention"},
		{"stripe_events", 6 * time.Hour, "retention"},
		{"email_tokens", 6 * time.Hour, "retention"},
		{"open_checkouts", 6 * time.Hour, "retention"},
		{"daily_pick_runs", 6 * time.Hour, "retention"},
		{"group_td", 6 * time.Hour, "retention"},
		{"path_points", 6 * time.Hour, "retention"},
		{"profile_visits", 6 * time.Hour, "retention"},
		{"retention_runs", 6 * time.Hour, "retention"},
		{"post_expiry", 5 * time.Minute, "post_expiry"},
		{"masked_rooms", 10 * time.Minute, "retention"},
		{"push_devices", 6 * time.Hour, "retention"},
		{"hotel_checkins", time.Minute, "geo_retention"},
		{"id_check_images", 10 * time.Minute, "retention"},
	}
	if e.chat != nil {
		want = append(want, subjectWant{"chat_messages", time.Minute, "chat_retention"})
	}
	got := reg.Subjects()
	if len(got) != len(want) {
		names := []string{}
		for _, s := range got {
			names = append(names, s.Name)
		}
		t.Fatalf("want %d subjects, the server registers %d: %v", len(want), len(got), names)
	}
	for i, w := range want {
		g := got[i]
		job := g.Job
		if job == "" {
			job = "retention"
		}
		if g.Name != w.name || g.Every != w.every || job != w.job {
			t.Errorf("subject %d: %s every %v job %q, want %s every %v job %q", i, g.Name, g.Every, job, w.name, w.every, w.job)
		}
		if strings.TrimSpace(g.Why) == "" || strings.TrimSpace(g.Keep) == "" {
			t.Errorf("%s must say how long it is kept and why", g.Name)
		}
	}
}

// Alerts watch jobs by the name they report under. Moving a job onto the
// scheduler must not rename it, or its stall alert goes quiet (or never fires).
func TestTheAlertsStillWatchTheJobsThatRun(t *testing.T) {
	e := setup(t)
	b, err := os.ReadFile("../../../ops/alerts.yml")
	if err != nil {
		t.Fatalf("cannot read ops/alerts.yml: %v", err)
	}
	watched := map[string]bool{}
	for _, m := range regexp.MustCompile(`job="([a-z_]+)"`).FindAllStringSubmatch(string(b), -1) {
		watched[m[1]] = true
	}
	if len(watched) < 2 {
		t.Fatalf("expected the alerts to watch at least the geo and chat retention jobs, found %v", watched)
	}
	reported := map[string]bool{}
	for _, s := range server.NewRetention(e.deps).Subjects() {
		job := s.Job
		if job == "" {
			job = "retention"
		}
		reported[job] = true
	}
	if e.chat == nil {
		delete(watched, "chat_retention") // chat storage is not configured here, so there is no such job
	}
	for job := range watched {
		if !reported[job] {
			t.Errorf("an alert watches the job %q but no retention subject reports under that name", job)
		}
	}
}

// The next cleanup must be a subject, not a ticker of its own that the registry
// does not know about. These are the only files allowed to start one, each for a
// job that is not retention.
func TestOnlyTheKnownJobsStartTheirOwnTicker(t *testing.T) {
	found := tickerFiles(t)
	sort.Strings(found)
	allowed := []string{
		"../digest/digest.go",        // sends the digest email
		"../matching/revealtimer.go", // opens a staged reveal when its time comes
		"../nudge/nudge.go",          // one reminder to a match that went quiet; deletes nothing
		"../random/service.go",       // pairs people waiting for a Random chat
		"../retention/retention.go",  // the scheduler itself
		"../safety/service.go",       // date-plan reminders and alerts
	}
	sort.Strings(allowed)
	if strings.Join(found, ",") != strings.Join(allowed, ",") {
		t.Errorf("time.NewTicker is used in %v, allowed in %v. A job that deletes records by age must be a retention.Subject registered in server.newRetention (it then runs on the shared scheduler, is recorded in the ledger and is covered by the coverage test); a job that does something else may be added to this list with its reason.", found, allowed)
	}
}

// tickerFiles lists the non-test Go files that start a time.NewTicker, ignoring
// comment lines. Their paths are relative to this package, like "../digest/digest.go".
func tickerFiles(t *testing.T) []string {
	t.Helper()
	var out []string
	for _, root := range []string{"..", "../../pkg", "../../cmd"} {
		err := filepath.Walk(root, func(p string, info os.FileInfo, err error) error {
			if err != nil || info.IsDir() || !strings.HasSuffix(p, ".go") || strings.HasSuffix(p, "_test.go") {
				return err
			}
			b, rerr := os.ReadFile(p)
			if rerr != nil {
				return rerr
			}
			for _, line := range strings.Split(string(b), "\n") {
				l := strings.TrimSpace(line)
				if !strings.HasPrefix(l, "//") && strings.Contains(l, "time.NewTicker(") {
					out = append(out, filepath.ToSlash(p))
					break
				}
			}
			return nil
		})
		if err != nil {
			t.Fatal(err)
		}
	}
	return out
}

func runSubject(t *testing.T, e *env, name string) retention.Result {
	t.Helper()
	res, ok := server.NewRetention(e.deps).Run(context.Background(), e.db, name)
	if !ok {
		t.Fatalf("%s is not registered", name)
	}
	if res.Err != nil {
		t.Fatalf("%s failed: %v", name, res.Err)
	}
	return res
}

func TestPostExpiryDeletesExpiredPostsAndKeepsLiveOnes(t *testing.T) {
	e := setup(t)
	author := e.user("Poster")
	mk := func(interval string) string {
		var id string
		if err := e.db.QueryRow(context.Background(), fmt.Sprintf(`
			INSERT INTO posts (author_id, kind, body, location, expires_at)
			VALUES ($1::uuid, 'moment', 'hello', ST_SetSRID(ST_MakePoint(0,0),4326)::geography, NOW() + INTERVAL '%s') RETURNING id::text`, interval), author).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	gone, kept := mk("-1 minute"), mk("1 hour")
	res := runSubject(t, e, "post_expiry")
	if e.count(`SELECT COUNT(*) FROM posts WHERE id=$1::uuid`, gone) != 0 {
		t.Error("an expired post must be deleted")
	}
	if e.count(`SELECT COUNT(*) FROM posts WHERE id=$1::uuid`, kept) != 1 {
		t.Error("a post that has not expired must stay")
	}
	if res.Deleted < 1 || res.Counts["deleted"] != res.Deleted {
		t.Errorf("the result must count what was deleted, under the kind the metrics always used: %+v", res)
	}
}

func TestMaskedRoomsGoAnHourAfterTheyEndWithTheirGameState(t *testing.T) {
	e := setup(t)
	member := e.user("Masked")
	mk := func(ago string) string {
		var id string
		if err := e.db.QueryRow(context.Background(), fmt.Sprintf(`INSERT INTO masked_rooms (ends_at) VALUES (NOW() - INTERVAL '%s') RETURNING id::text`, ago)).Scan(&id); err != nil {
			t.Fatal(err)
		}
		e.exec(`INSERT INTO group_td (room_id, play_order, turn_user) VALUES ($1::uuid, ARRAY[$2::uuid], $2::uuid)`, id, member)
		return id
	}
	old, recent := mk("2 hours"), mk("30 minutes")
	res := runSubject(t, e, "masked_rooms")
	if e.count(`SELECT COUNT(*) FROM masked_rooms WHERE id=$1::uuid`, old) != 0 || e.count(`SELECT COUNT(*) FROM group_td WHERE room_id=$1::uuid`, old) != 0 {
		t.Error("a room that ended over an hour ago must go, with its game state")
	}
	if e.count(`SELECT COUNT(*) FROM masked_rooms WHERE id=$1::uuid`, recent) != 1 || e.count(`SELECT COUNT(*) FROM group_td WHERE room_id=$1::uuid`, recent) != 1 {
		t.Error("a room that ended less than an hour ago must stay")
	}
	if res.Deleted < 1 {
		t.Errorf("the result must count the deleted rooms: %+v", res)
	}
}

func TestPushTokensNotSeenFor90DaysGo(t *testing.T) {
	e := setup(t)
	member := e.user("Device")
	k := rand.Int63()
	oldTok, freshTok := fmt.Sprintf("old-%d", k), fmt.Sprintf("fresh-%d", k)
	e.exec(`INSERT INTO push_devices (user_id, platform, token, last_seen) VALUES ($1::uuid,'android',$2, NOW() - INTERVAL '91 days'), ($1::uuid,'android',$3, NOW() - INTERVAL '89 days')`, member, oldTok, freshTok)
	res := runSubject(t, e, "push_devices")
	if e.count(`SELECT COUNT(*) FROM push_devices WHERE token=$1`, oldTok) != 0 {
		t.Error("a token not seen for 91 days must be deleted")
	}
	if e.count(`SELECT COUNT(*) FROM push_devices WHERE token=$1`, freshTok) != 1 {
		t.Error("a token seen 89 days ago must stay")
	}
	if res.Deleted < 1 {
		t.Errorf("the result must count the deleted tokens: %+v", res)
	}
}

func TestIDCheckImagesAreDeletedOnceTheCheckIsDecided(t *testing.T) {
	e := setup(t)
	member := e.user("Applicant")
	dir := filepath.Join(e.deps.Cfg.MediaDir, "idcheck")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	// the local store keeps an image at <uuid>.jpg and refuses any other key
	idKey, selfieKey := uuid.NewString(), uuid.NewString()
	for _, f := range []string{idKey + ".jpg", selfieKey + ".jpg"} {
		if err := os.WriteFile(filepath.Join(dir, f), []byte("x"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	e.exec(`INSERT INTO id_checks (user_id, status, code, expires_at, id_key, selfie_key, submitted_at) VALUES ($1::uuid,'approved','1234', NOW() + INTERVAL '1 day', $2, $3, NOW())`, member, idKey, selfieKey)

	// A check whose image cannot be deleted (the store refuses a key that is not a
	// uuid) is left for the next pass and must not be counted as deleted.
	stuck := e.user("Stuck applicant")
	e.exec(`INSERT INTO id_checks (user_id, status, code, expires_at, id_key, submitted_at) VALUES ($1::uuid,'rejected','5678', NOW() + INTERVAL '1 day', 'not-a-uuid', NOW())`, stuck)
	withKeys := `SELECT COUNT(*) FROM id_checks WHERE status IN ('approved','rejected','expired') AND (id_key IS NOT NULL OR selfie_key IS NOT NULL)`
	before := e.count(withKeys)

	res := runSubject(t, e, "id_check_images")
	if after := e.count(withKeys); res.Deleted != before-after {
		t.Errorf("the result must count exactly the checks that lost their images: deleted %d, but %d had them before and %d after", res.Deleted, before, after)
	}
	if e.count(`SELECT COUNT(*) FROM id_checks WHERE user_id=$1::uuid AND id_key='not-a-uuid'`, stuck) != 1 {
		t.Error("an image that could not be deleted must stay recorded, so the next pass retries it")
	}
	for _, f := range []string{idKey + ".jpg", selfieKey + ".jpg"} {
		if _, err := os.Stat(filepath.Join(dir, f)); err == nil {
			t.Errorf("%s must be deleted once the check is decided", f)
		}
	}
	if e.count(`SELECT COUNT(*) FROM id_checks WHERE user_id=$1::uuid AND id_key IS NULL AND selfie_key IS NULL`, member) != 1 {
		t.Error("the check must no longer point at the deleted images")
	}
	if res.Deleted < 1 {
		t.Errorf("the result must count the checks whose images were deleted: %+v", res)
	}
}

// The hotel and chat jobs have their own tests (geo and chat retention); here
// only that they run through the registry and report what the metrics always had.
func TestHotelAndChatRetentionReportTheirNamedCounts(t *testing.T) {
	e := setup(t)
	hotel := runSubject(t, e, "hotel_checkins")
	for _, k := range []string{"purged_stays", "auto_checkouts"} {
		if _, ok := hotel.Counts[k]; !ok {
			t.Errorf("hotel_checkins must report %q", k)
		}
	}
	if e.chat == nil {
		return
	}
	chat := runSubject(t, e, "chat_messages")
	if _, ok := chat.Counts["burned_messages"]; !ok {
		t.Error("chat_messages must report burned_messages")
	}
}

// StartJobs starts the scheduler: every subject runs once at the start and
// leaves a row in the ledger.
func TestStartJobsRunsEverySubjectAtOnceAndRecordsIt(t *testing.T) {
	e := setup(t)
	want := len(server.NewRetention(e.deps).Subjects())
	mark := ledgerMark(e)
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	server.StartJobs(ctx, e.deps)

	var got int
	deadline := time.Now().Add(20 * time.Second)
	for time.Now().Before(deadline) {
		got = e.count(`SELECT COUNT(DISTINCT subject) FROM retention_runs WHERE id > $1`, mark)
		if got >= want {
			break
		}
		time.Sleep(200 * time.Millisecond)
	}
	if got < want {
		t.Errorf("StartJobs should have run all %d subjects at once, the ledger shows %d", want, got)
	}
}

// The hotel job is retention with a promise behind it: a stay's data is gone a
// day after it ends. Run through the registry, it must really purge, and must
// leave a stay that is not yet due.
func TestHotelCheckinsSubjectPurgesADueStayAndKeepsOneNotYetDue(t *testing.T) {
	e := setup(t)
	hotel := e.hotel(40.0, -74.0)
	due, notDue := e.user("Due guest"), e.user("Current guest")
	e.exec(`INSERT INTO hotel_checkins (user_id, hotel_id, checked_in_at, checked_out_at, auto_delete_at) VALUES ($1::uuid, $2::uuid, NOW() - INTERVAL '3 days', NOW() - INTERVAL '2 days', NOW() - INTERVAL '1 hour')`, due, hotel)
	e.exec(`INSERT INTO hotel_checkins (user_id, hotel_id, checked_in_at, checked_out_at, auto_delete_at) VALUES ($1::uuid, $2::uuid, NOW() - INTERVAL '2 days', NOW() - INTERVAL '1 hour', NOW() + INTERVAL '23 hours')`, notDue, hotel)

	res := runSubject(t, e, "hotel_checkins")
	if e.count(`SELECT COUNT(*) FROM hotel_checkins WHERE user_id=$1::uuid`, due) != 0 {
		t.Error("a stay past its delete time must be purged")
	}
	if e.count(`SELECT COUNT(*) FROM hotel_checkins WHERE user_id=$1::uuid`, notDue) != 1 {
		t.Error("a stay still inside its 24 hours must stay")
	}
	if res.Deleted < 1 || res.Counts["purged_stays"] != res.Deleted {
		t.Errorf("the result must count the purged stays, under the kind the metrics always used: %+v", res)
	}
}

// Chat messages live in MongoDB. A message whose timer has run out is deleted by
// the job; one whose timer has not is kept.
func TestChatMessagesSubjectDeletesABurnedMessageAndKeepsOneStillTimed(t *testing.T) {
	e := needChat(t)
	ctx := context.Background()
	_, _, mid := e.matched()
	coll := e.deps.Mongo.DB.Collection("chat_messages")
	burned, timed := bson.NewObjectID(), bson.NewObjectID()
	for id, at := range map[bson.ObjectID]time.Time{burned: time.Now().Add(-time.Minute), timed: time.Now().Add(time.Hour)} {
		if _, err := coll.InsertOne(ctx, bson.M{"_id": id, "match_id": mid, "type": "text", "ciphertext": "AAAA", "burn_at": at, "created_at": time.Now()}); err != nil {
			t.Fatal(err)
		}
	}

	res := runSubject(t, e, "chat_messages")
	if n, _ := coll.CountDocuments(ctx, bson.M{"_id": burned}); n != 0 {
		t.Error("a message whose timer has run out must be deleted")
	}
	if n, _ := coll.CountDocuments(ctx, bson.M{"_id": timed}); n != 1 {
		t.Error("a message whose timer has not run out must stay")
	}
	if res.Deleted < 1 || res.Counts["burned_messages"] != res.Deleted {
		t.Errorf("the result must count the burned messages, under the kind the metrics always used: %+v", res)
	}
}
