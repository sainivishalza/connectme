package integration

import (
	"context"
	"strings"
	"testing"
)

// A recipient reports a drink without ever learning who sent it. The report is
// filed against the sender at that moment, so it survives the drink's own
// record, and the record outlives the stay's other data (30 days from checkout)
// so a drink can still be reported and traced after the stay is deleted.
func TestDrinkCanBeReportedAndTracedAfterTheStay(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	lat, lng := randomBase()
	hotelID := e.hotel(lat, lng)
	sender, recipient, stranger := e.user("Sender Sam"), e.user("Recipient Rae"), e.user("Stranger Sue")
	e.locate(sender, lat, lng)
	e.locate(recipient, lat+0.0003, lng+0.0003)
	for _, u := range []string{sender, recipient} {
		if c, b := e.call("POST", "/geo/checkin", map[string]string{"hotel_id": hotelID}, u); c != 201 {
			t.Fatalf("check-in: %d %s", c, b)
		}
	}
	if c, b := e.call("POST", "/geo/hotels/"+hotelID+"/drink", map[string]string{"to_ref": e.refOf(recipient)}, sender); c != 204 {
		t.Fatalf("drink: %d %s", c, b)
	}
	var drinkID string
	if err := e.db.QueryRow(ctx, `SELECT id::text FROM hotel_drinks WHERE from_id=$1`, sender).Scan(&drinkID); err != nil {
		t.Fatal(err)
	}
	path := "/moderation/drinks/" + drinkID + "/report"

	// Only the recipient can report it; everyone else finds nothing.
	for who, uid := range map[string]string{"sender": sender, "stranger": stranger} {
		if c, _ := e.call("POST", path, map[string]string{"reason": "harassment"}, uid); c != 404 {
			t.Errorf("%s reporting someone else's drink: want 404, got %d", who, c)
		}
	}
	if c, _ := e.call("POST", path, map[string]string{"reason": "nonsense"}, recipient); c != 422 {
		t.Errorf("unknown reason: want 422, got %d", c)
	}
	if c, b := e.call("POST", path, map[string]string{"reason": "harassment"}, recipient); c != 204 {
		t.Fatalf("report: %d %s", c, b)
	}
	e.call("POST", path, map[string]string{"reason": "harassment"}, recipient) // twice is a no-op
	if n := e.count(`SELECT COUNT(*) FROM reports WHERE reporter_id=$1 AND reported_id=$2 AND ref_kind='drink' AND ref_id=$3::uuid AND status='open'`, recipient, sender, drinkID); n != 1 {
		t.Fatalf("exactly one open report against the sender, got %d", n)
	}

	// The stay ends and its data is purged; the drink's record is kept 30 days.
	if c, _ := e.call("POST", "/geo/checkout", nil, sender); c != 204 {
		t.Fatal("checkout")
	}
	e.exec(`UPDATE hotel_checkins SET auto_delete_at = NOW() - INTERVAL '1 minute' WHERE user_id=$1`, sender)
	svc := server_geo(e)
	if _, err := svc.RunOnce(ctx); err != nil {
		t.Fatal(err)
	}
	if n := e.count(`SELECT COUNT(*) FROM hotel_checkins WHERE user_id=$1`, sender); n != 0 {
		t.Fatal("the stay's data must still be purged after 24 hours")
	}
	mod := e.newUser("moderator", true, "Mod")
	if c, body := e.callAs("GET", "/moderation/drinks/"+drinkID+"/sender", nil, mod, "moderator"); c != 200 || !strings.Contains(string(body), hotelID) {
		t.Fatalf("staff must still be able to trace a drink after the stay is purged, with its hotel: %d %s", c, body)
	}

	// Past its 30 days the record is deleted, unless an open report is about it.
	e.exec(`UPDATE hotel_drinks SET kept_until = NOW() - INTERVAL '1 minute' WHERE id=$1::uuid`, drinkID)
	if _, err := svc.RunOnce(ctx); err != nil {
		t.Fatal(err)
	}
	if n := e.count(`SELECT COUNT(*) FROM hotel_drinks WHERE id=$1::uuid`, drinkID); n != 1 {
		t.Fatal("a drink with an open report must be kept past its retention")
	}
	e.exec(`UPDATE reports SET status='dismissed' WHERE ref_kind='drink' AND ref_id=$1::uuid`, drinkID)
	if _, err := svc.RunOnce(ctx); err != nil {
		t.Fatal(err)
	}
	if n := e.count(`SELECT COUNT(*) FROM hotel_drinks WHERE id=$1::uuid`, drinkID); n != 0 {
		t.Fatal("once the report is closed the expired record must go")
	}
	if n := e.count(`SELECT COUNT(*) FROM reports WHERE ref_kind='drink' AND ref_id=$1::uuid`, drinkID); n != 1 {
		t.Fatal("the report must survive the drink's record")
	}
	// And it can no longer be reported, since there is nothing to trace.
	if c, _ := e.call("POST", path, map[string]string{"reason": "harassment"}, recipient); c != 404 {
		t.Errorf("reporting a drink whose record is gone: want 404, got %d", c)
	}
}

// A drink's record holds its sender's data for 30 days, so deleting an account
// must delete the drinks it sent and received, not leave them behind.
func TestErasingAnAccountDeletesItsDrinkRecords(t *testing.T) {
	e := needChat(t)
	lat, lng := randomBase()
	hotelID := e.hotel(lat, lng)
	sender, _ := e.userWithPassword("Sender Erasing")
	recipient := e.user("Recipient Staying")
	e.locate(sender, lat, lng)
	e.locate(recipient, lat+0.0003, lng+0.0003)
	for _, u := range []string{sender, recipient} {
		if c, b := e.call("POST", "/geo/checkin", map[string]string{"hotel_id": hotelID}, u); c != 201 {
			t.Fatalf("check-in: %d %s", c, b)
		}
	}
	if c, b := e.call("POST", "/geo/hotels/"+hotelID+"/drink", map[string]string{"to_ref": e.refOf(recipient)}, sender); c != 204 {
		t.Fatalf("drink: %d %s", c, b)
	}
	// And one the other way, so both directions are covered.
	if c, b := e.call("POST", "/geo/hotels/"+hotelID+"/drink", map[string]string{"to_ref": e.refOf(sender)}, recipient); c != 204 {
		t.Fatalf("drink back: %d %s", c, b)
	}
	if n := e.count(`SELECT COUNT(*) FROM hotel_drinks WHERE from_id=$1 OR to_id=$1`, sender); n != 2 {
		t.Fatalf("setup: want 2 drink records, got %d", n)
	}
	if c := e.erase(sender, erasePW, "DELETE"); c != 204 {
		t.Fatalf("erase: %d", c)
	}
	if n := e.count(`SELECT COUNT(*) FROM hotel_drinks WHERE from_id=$1 OR to_id=$1`, sender); n != 0 {
		t.Errorf("erasing an account must delete the drink records it sent and received, %d remain", n)
	}
}
