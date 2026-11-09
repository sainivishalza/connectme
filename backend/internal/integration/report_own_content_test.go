package integration

import "testing"

// A report is for someone else's content. Reporting your own post or comment
// answers "not found", the same as for content you cannot see, and files nothing.
func TestNobodyCanReportTheirOwnPostOrComments(t *testing.T) {
	e := setup(t)
	author, reader := e.user("Own Author"), e.user("Own Reader")
	lat, lng := randomBase()
	e.locate(author, lat, lng) // posting needs a location
	e.locate(reader, lat+0.001, lng+0.001)

	// A post (a universe post is visible to everyone).
	c, post := e.post(author, "universe", "A thought of my own")
	if c != 201 {
		t.Fatalf("post: %d", c)
	}
	if c, _ := e.call("POST", "/social/posts/"+post.ID+"/report", map[string]string{"reason": "spam"}, author); c != 404 {
		t.Errorf("reporting your own post: want 404, got %d", c)
	}
	if n := e.count(`SELECT COUNT(*) FROM reports WHERE reporter_id=$1::uuid`, author); n != 0 {
		t.Errorf("reporting your own post must file nothing: %d", n)
	}
	if c, _ := e.call("POST", "/social/posts/"+post.ID+"/report", map[string]string{"reason": "spam"}, reader); c != 204 {
		t.Errorf("control: someone else can report it: %d", c)
	}

	// A comment on that post.
	_, comment := e.comment(reader, post.ID, "A comment from the reader")
	if comment.ID == "" {
		t.Fatal("comment was not created")
	}
	if c, _ := e.call("POST", "/social/comments/"+comment.ID+"/report", map[string]string{"reason": "spam"}, reader); c != 404 {
		t.Errorf("reporting your own comment: want 404, got %d", c)
	}
	if n := e.count(`SELECT COUNT(*) FROM reports WHERE reporter_id=$1::uuid`, reader); n != 1 { // only the post report above
		t.Errorf("reporting your own comment must file nothing more: %d reports", n)
	}
	if c, _ := e.call("POST", "/social/comments/"+comment.ID+"/report", map[string]string{"reason": "spam"}, author); c != 204 {
		t.Errorf("control: someone else can report the comment: %d", c)
	}

	// A comment on a video.
	owner, fan := e.user("Clip Owner Own"), e.user("Clip Fan Own")
	cv, v := e.uploadVideo(owner, "short", "A clip", fakeMP4(5, 500))
	if cv != 201 {
		t.Fatalf("upload: %d", cv)
	}
	cc, vc := e.videoComment(fan, v.ID, "Nice clip")
	if cc != 201 {
		t.Fatalf("video comment: %d", cc)
	}
	if c, _ := e.call("POST", "/videos/comments/"+vc.ID+"/report", map[string]string{"reason": "spam"}, fan); c != 404 {
		t.Errorf("reporting your own video comment: want 404, got %d", c)
	}
	if n := e.count(`SELECT COUNT(*) FROM reports WHERE reporter_id=$1::uuid`, fan); n != 0 {
		t.Errorf("reporting your own video comment must file nothing: %d", n)
	}
	if c, _ := e.call("POST", "/videos/comments/"+vc.ID+"/report", map[string]string{"reason": "spam"}, owner); c != 204 {
		t.Errorf("control: someone else can report the video comment: %d", c)
	}
}
