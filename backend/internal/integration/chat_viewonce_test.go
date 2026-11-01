package integration

import (
	"bytes"
	"context"
	"testing"
	"time"

	"go.mongodb.org/mongo-driver/v2/bson"
)

// uploadChatMedia stores an opaque blob and returns its id.
func (e *env) uploadChatMedia(uid, matchID, query string, blob []byte) (int, string) {
	e.t.Helper()
	c, body := e.raw("POST", "/chat/matches/"+matchID+"/media"+query, blob, uid)
	var up struct {
		MediaID string `json:"media_id"`
	}
	if c == 201 {
		decodeInto(e.t, body, &up)
	}
	return c, up.MediaID
}

// A view-once photo or video can be opened by the person it was sent to, a
// retry shortly afterwards works (a dropped connection must not lose it), then
// it is gone for good. The sender and strangers can never open it.
func TestViewOnceMediaOpensOnce(t *testing.T) {
	e := needChat(t)
	ctx := context.Background()
	a, b, mid := e.matched()
	stranger := e.user("Stranger")
	blob := bytes.Repeat([]byte{0x5A, 0xA5}, 6000)

	c, media := e.uploadChatMedia(a, mid, "?kind=video", blob)
	if c != 201 {
		t.Fatalf("upload: %d", c)
	}
	c, m := e.send(a, mid, map[string]any{"type": "video", "ciphertext": ct("key"), "media_id": media, "view_once": true})
	if c != 201 || !m.ViewOnce || m.OpenedAt != nil {
		t.Fatalf("send view-once video: %d %+v", c, m)
	}

	if c, _ := e.raw("GET", "/chat/media/"+media, nil, a); c != 404 {
		t.Errorf("the sender opened their own view-once media: %d", c)
	}
	if c, _ := e.raw("GET", "/chat/media/"+media, nil, stranger); c != 404 {
		t.Errorf("a stranger opened view-once media: %d", c)
	}
	if l := e.list(b, mid); len(l) != 1 || !l[0].ViewOnce || l[0].OpenedAt != nil {
		t.Fatalf("before opening: %+v", l)
	}

	c, got := e.raw("GET", "/chat/media/"+media, nil, b)
	if c != 200 || !bytes.Equal(got, blob) {
		t.Fatalf("first open: %d (%d bytes)", c, len(got))
	}
	if c, got := e.raw("GET", "/chat/media/"+media, nil, b); c != 200 || !bytes.Equal(got, blob) {
		t.Errorf("a retry right after opening must still work: %d", c)
	}
	for _, who := range []string{a, b} {
		l := e.list(who, mid)
		if len(l) != 1 || l[0].OpenedAt == nil || !l[0].ViewOnce {
			t.Errorf("after opening (%s): %+v", who, l)
		}
	}

	// Once the retry window has passed the clip is gone, and the key with it.
	oid, _ := bson.ObjectIDFromHex(m.ID)
	if _, err := e.deps.Mongo.Collection("chat_messages").UpdateOne(ctx, bson.M{"_id": oid},
		bson.M{"$set": bson.M{"opened_at": time.Now().Add(-10 * time.Minute)}}); err != nil {
		t.Fatal(err)
	}
	if c, _ := e.raw("GET", "/chat/media/"+media, nil, b); c != 404 {
		t.Errorf("opened media after the window: %d", c)
	}
	if _, err := e.chat.RunJob(ctx); err != nil {
		t.Fatal(err)
	}
	if n, _ := e.deps.Mongo.Collection("chat_media").CountDocuments(ctx, bson.M{"_id": media}); n != 0 {
		t.Error("the blob record survived the job")
	}
	l := e.list(b, mid)
	if len(l) != 1 || l[0].OpenedAt == nil || l[0].MediaID != "" || l[0].Ciphertext != "" {
		t.Errorf("an opened view-once message must keep only the fact that it was opened: %+v", l)
	}
}

// Only photos, videos and voice notes can be view-once, only in a 1:1 chat, and
// not together with a disappearing timer.
func TestViewOnceRules(t *testing.T) {
	e := needChat(t)
	a1, a2, b1, gm := e.matchedDoubles(t)
	_ = a2
	a, _, mid := e.matched()

	if c, _ := e.send(a, mid, map[string]any{"type": "text", "ciphertext": ct("hi"), "view_once": true}); c != 422 {
		t.Errorf("view-once text: %d", c)
	}
	_, media := e.uploadChatMedia(a, mid, "", []byte("img"))
	if c, _ := e.send(a, mid, map[string]any{"type": "image", "ciphertext": ct("k"), "media_id": media, "view_once": true, "burn_after_s": 30}); c != 422 {
		t.Errorf("view-once with a disappearing timer: %d", c)
	}
	if c, _ := e.send(a, mid, map[string]any{"type": "image", "ciphertext": ct("k"), "media_id": media, "view_once": true}); c != 201 {
		t.Errorf("view-once image: %d", c)
	}
	_, voice := e.uploadChatMedia(a, mid, "", []byte("voice"))
	if c, _ := e.send(a, mid, map[string]any{"type": "voice", "ciphertext": ct("k"), "media_id": voice, "view_once": true}); c != 201 {
		t.Errorf("view-once voice note: %d", c)
	}
	// Plain video works too, and is not view-once unless asked.
	_, vid := e.uploadChatMedia(a, mid, "?kind=video", []byte("clip"))
	c, m := e.send(a, mid, map[string]any{"type": "video", "ciphertext": ct("k"), "media_id": vid})
	if c != 201 || m.ViewOnce {
		t.Errorf("plain video: %d %+v", c, m)
	}

	// Several people read a group chat, so "once" is meaningless there.
	_, gmedia := e.uploadChatMedia(a1, gm, "", []byte("img"))
	if c, _ := e.send(a1, gm, map[string]any{"type": "image", "ciphertext": ct("k"), "media_id": gmedia, "view_once": true}); c != 422 {
		t.Errorf("view-once in a group chat: %d", c)
	}
	_ = b1
}

// Clips may be longer than photos, but not unlimited.
func TestVideoMessageSizeLimit(t *testing.T) {
	e := needChat(t)
	a, _, mid := e.matched()
	if c, _ := e.uploadChatMedia(a, mid, "?kind=video", bytes.Repeat([]byte{1}, 9<<20)); c != 201 {
		t.Errorf("a 9 MB clip: %d", c)
	}
	if c, _ := e.uploadChatMedia(a, mid, "?kind=video", bytes.Repeat([]byte{1}, 25<<20)); c != 413 {
		t.Errorf("a 25 MB clip: %d", c)
	}
	if c, _ := e.uploadChatMedia(a, mid, "", bytes.Repeat([]byte{1}, 9<<20)); c != 413 {
		t.Errorf("a 9 MB photo must still be refused: %d", c)
	}
}

// A view-once message nobody opens does not sit on the server forever.
func TestUnopenedViewOnceExpires(t *testing.T) {
	e := needChat(t)
	ctx := context.Background()
	a, b, mid := e.matched()
	_, media := e.uploadChatMedia(a, mid, "", []byte("img"))
	_, m := e.send(a, mid, map[string]any{"type": "image", "ciphertext": ct("k"), "media_id": media, "view_once": true})
	oid, _ := bson.ObjectIDFromHex(m.ID)
	if _, err := e.deps.Mongo.Collection("chat_messages").UpdateOne(ctx, bson.M{"_id": oid},
		bson.M{"$set": bson.M{"created_at": time.Now().Add(-15 * 24 * time.Hour)}}); err != nil {
		t.Fatal(err)
	}
	if c, _ := e.raw("GET", "/chat/media/"+media, nil, b); c != 404 {
		t.Errorf("an expired view-once message opened: %d", c)
	}
	if _, err := e.chat.RunJob(ctx); err != nil {
		t.Fatal(err)
	}
	if l := e.list(b, mid); len(l) != 1 || l[0].OpenedAt == nil || l[0].MediaID != "" {
		t.Errorf("after expiry: %+v", l)
	}
}
