package authaudit

import (
	"strings"
	"testing"
)

func TestNetworkKeepsOnlyACoarseNetwork(t *testing.T) {
	for in, want := range map[string]string{
		"203.0.113.77":                        "203.0.113.0/24",
		"2001:db8:abcd:1234:5678:9abc:def0:1": "2001:db8:abcd::/48",
		"::ffff:198.51.100.9":                 "198.51.100.0/24",
		"":                                    "",
		"unknown":                             "",
		"not an address":                      "",
	} {
		if got := Network(in); got != want {
			t.Errorf("Network(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestEmailHashIsStableShortAndHidesTheAddress(t *testing.T) {
	a, b := EmailHash("guess@example.com"), EmailHash("guess@example.com")
	if a != b || len(a) != 16 {
		t.Fatalf("hash not stable or not 16 characters: %q %q", a, b)
	}
	if a == EmailHash("other@example.com") {
		t.Fatal("different addresses share a hash")
	}
	if strings.Contains(a, "guess") || EmailHash("") != "" {
		t.Fatalf("unexpected hash content: %q", a)
	}
}
