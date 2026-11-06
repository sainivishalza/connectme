package integration

import (
	"bytes"
	"context"
	"testing"
	"time"

	"go.mongodb.org/mongo-driver/v2/bson"
)

// A disappearing message lives for min(its timer counted from the read, 30
// days counted from the send). The timer only starts on a read, so without the
// cap a message nobody opens would stay until its conversation ended.
func TestDisappearingMessagesHaveAMaximumLifetime(t *testing.T) {
	e := needChat(t)
	ctx := context.Background()
	coll := e.deps.Mongo.Collection("chat_messages")
	old := time.Now().Add(-31 * 24 * time.Hour)
	age := func(id string, to time.Time) {
		t.Helper()
		oid, err := bson.ObjectIDFromHex(id)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := coll.UpdateOne(ctx, bson.M{"_id": oid}, bson.M{"$set": bson.M{"created_at": to}}); err != nil {
			t.Fatal(err)
		}
	}
	exists := func(id string) bool {
		t.Helper()
		oid, _ := bson.ObjectIDFromHex(id)
		n, err := coll.CountDocuments(ctx, bson.M{"_id": oid})
		if err != nil {
			t.Fatal(err)
		}
		return n == 1
	}

	a, b, mid := e.matched()
	_, unread := e.send(a, mid, map[string]any{"type": "text", "ciphertext": ct("never read"), "burn_after_s": 86400})
	_, plain := e.send(a, mid, map[string]any{"type": "text", "ciphertext": ct("no timer")})
	_, young := e.send(a, mid, map[string]any{"type": "text", "ciphertext": ct("recent"), "burn_after_s": 3600})
	blob := bytes.Repeat([]byte{0xAB, 0xCD}, 500)
	_, upBody := e.raw("POST", "/chat/matches/"+mid+"/media", blob, a)
	var up struct {
		MediaID string `json:"media_id"`
	}
	decodeInto(t, upBody, &up)
	c, media := e.send(a, mid, map[string]any{"type": "image", "ciphertext": ct("key"), "media_id": up.MediaID, "burn_after_s": 3600})
	if c != 201 {
		t.Fatalf("send media: %d", c)
	}
	for _, id := range []string{unread.ID, plain.ID, media.ID} {
		age(id, old)
	}

	// A group conversation too: its messages are in the same store.
	a1, _, _, gm := e.matchedDoubles(t)
	groupIn, err := coll.InsertOne(ctx, bson.M{"match_id": gm, "sender_id": a1, "type": "text", "ciphertext": ct("g"), "burn_after_s": 60, "created_at": old})
	if err != nil {
		t.Fatal(err)
	}

	if _, err := e.chat.RunJob(ctx); err != nil {
		t.Fatal(err)
	}
	if exists(unread.ID) {
		t.Error("a timer message nobody read must be gone 31 days after it was sent")
	}
	if exists(media.ID) {
		t.Error("a timer attachment must be gone with it")
	}
	if cd, _ := e.raw("GET", "/chat/media/"+up.MediaID, nil, b); cd != 404 {
		t.Errorf("the attachment's blob must be deleted too, got %d", cd)
	}
	if n, _ := coll.CountDocuments(ctx, bson.M{"_id": groupIn.InsertedID}); n != 0 {
		t.Error("the limit applies to group conversations too")
	}
	if !exists(plain.ID) {
		t.Error("a message with no timer is not a disappearing message and must stay")
	}
	if !exists(young.ID) {
		t.Error("a timer message younger than 30 days must stay until it is read and its timer runs out")
	}

	// An open report pauses the limit for that conversation until it is closed.
	ra, rb, rmid := e.matched()
	_, held := e.send(ra, rmid, map[string]any{"type": "text", "ciphertext": ct("reported"), "burn_after_s": 3600})
	age(held.ID, old)
	if c, body := e.call("POST", "/moderation/reports", map[string]any{"ref": e.refOf(ra), "reason": "harassment"}, rb); c/100 != 2 {
		t.Fatalf("report: %d %s", c, body)
	}
	if _, err := e.chat.RunJob(ctx); err != nil {
		t.Fatal(err)
	}
	if !exists(held.ID) {
		t.Fatal("an overdue message in a conversation with an open report must be kept")
	}
	e.exec(`UPDATE reports SET status='dismissed' WHERE reporter_id=$1 AND reported_id=$2`, rb, ra)
	if _, err := e.chat.RunJob(ctx); err != nil {
		t.Fatal(err)
	}
	if exists(held.ID) {
		t.Error("once the report is closed the overdue message goes at the next pass")
	}
}
