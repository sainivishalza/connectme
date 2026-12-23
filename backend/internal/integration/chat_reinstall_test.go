package integration

import (
	"bytes"
	"encoding/base64"
	"testing"
)

// A reinstall makes a new identity key. The single-use keys of the old one can
// no longer be answered by anyone, so none of them may be handed out again.
func TestANewIdentityRetiresTheOldSingleUseKeys(t *testing.T) {
	e := needChat(t)
	a := e.user("Reinstaller")
	key := func(seed byte) string { return base64.StdEncoding.EncodeToString(bytes.Repeat([]byte{seed}, 33)) }
	upload := func(identity byte, ids ...int) {
		t.Helper()
		pre := []map[string]any{}
		for _, id := range ids {
			pre = append(pre, map[string]any{"key_id": id, "public_key": key(byte(id))})
		}
		if c, body := e.call("POST", "/chat/keys", map[string]any{
			"registration_id": 7, "identity_key": key(identity), "signed_prekey_id": 1,
			"signed_prekey": key(2), "signed_prekey_sig": key(3), "one_time_prekeys": pre,
		}, a); c != 204 {
			t.Fatalf("upload: %d %s", c, body)
		}
	}
	stored := func() int {
		return e.count(`SELECT COUNT(*) FROM one_time_prekeys WHERE user_id=$1::uuid`, a)
	}

	upload(1, 150, 151)
	upload(1, 152) // the same phone topping up keeps what is there
	if n := stored(); n != 3 {
		t.Fatalf("after a top-up: %d keys, want 3", n)
	}
	upload(9, 1) // a new install
	if n := stored(); n != 1 {
		t.Errorf("after a new identity: %d keys, want only the new one", n)
	}
}
