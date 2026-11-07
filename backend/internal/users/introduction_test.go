package users

import (
	"go/ast"
	"go/parser"
	"go/token"
	"reflect"
	"sort"
	"testing"
)

// Every IntroductionKind declared in the code must have a row in
// introductionRules. This reads the source rather than a list kept beside the
// table, so adding a kind and forgetting its row fails here. It is what makes
// "the next introduction gets the anonymity rules" true instead of hoped for.
func TestEveryIntroductionKindHasARule(t *testing.T) {
	fset := token.NewFileSet()
	f, err := parser.ParseFile(fset, "introduction.go", nil, 0)
	if err != nil {
		t.Fatal(err)
	}
	var kinds, rows []string
	for _, d := range f.Decls {
		gd, ok := d.(*ast.GenDecl)
		if !ok {
			continue
		}
		switch gd.Tok {
		case token.CONST:
			inKind := false
			for _, sp := range gd.Specs {
				vs := sp.(*ast.ValueSpec)
				if id, ok := vs.Type.(*ast.Ident); ok {
					inKind = id.Name == "IntroductionKind"
				}
				if inKind {
					for _, n := range vs.Names {
						if n.Name != "_" {
							kinds = append(kinds, n.Name)
						}
					}
				}
			}
		case token.VAR:
			for _, sp := range gd.Specs {
				vs := sp.(*ast.ValueSpec)
				if len(vs.Names) != 1 || vs.Names[0].Name != "introductionRules" || len(vs.Values) != 1 {
					continue
				}
				lit, ok := vs.Values[0].(*ast.CompositeLit)
				if !ok {
					t.Fatal("introductionRules must be a map literal so every row can be seen")
				}
				for _, el := range lit.Elts {
					if id, ok := el.(*ast.KeyValueExpr).Key.(*ast.Ident); ok {
						rows = append(rows, id.Name)
					}
				}
			}
		}
	}
	if len(kinds) < 3 {
		t.Fatalf("found %d IntroductionKind constants; the source scan is broken", len(kinds))
	}
	sort.Strings(kinds)
	sort.Strings(rows)
	have := map[string]bool{}
	for _, r := range rows {
		have[r] = true
	}
	for _, k := range kinds {
		if !have[k] {
			t.Errorf("%s has no row in introductionRules: add what its card keeps", k)
		}
	}
	if len(rows) != len(kinds) {
		t.Errorf("introductionRules has %d rows for %d kinds (%v vs %v)", len(rows), len(kinds), rows, kinds)
	}
}

// What each kind of introduction shows, for an anonymous and a full card. The
// expected cards are written out by hand, not derived from the rules.
func TestIntroduceTable(t *testing.T) {
	for _, mode := range []Mode{ModeIncognito, ModeHotel} {
		anon := PublicProfile{Ref: "own-ref", Anonymous: true, Mode: mode, Tags: []string{"hiking", "Jazz", "chess"},
			Intro: "hi", Mood: "calm", Distance: "within 2 km", QuizMatch: 70, IDVerified: true, VIP: true}
		full := PublicProfile{Ref: "own-ref", Anonymous: false, Mode: ModeOpen, DisplayName: "Sam", Tags: []string{"hiking"}, Intro: "hi"}
		viewer := []string{"jazz ", "Chess", "golf"}

		cases := []struct {
			name string
			in   Introduction
			card PublicProfile
			want PublicProfile
		}{
			{"nearby, anonymous: as projected", Introduction{Kind: IntroNearby}, anon, anon},
			{"random pairing, anonymous: pairing alias, shared interests only",
				Introduction{Kind: IntroRandomPairing, Scope: "m1", ViewerTags: viewer}, anon,
				PublicProfile{Ref: "pairing:m1", Anonymous: true, Mode: mode, Tags: []string{"Jazz", "chess"}}},
			{"random pairing, no shared interests: empty list, not null",
				Introduction{Kind: IntroRandomPairing, Scope: "m1", ViewerTags: []string{"golf"}}, anon,
				PublicProfile{Ref: "pairing:m1", Anonymous: true, Mode: mode, Tags: []string{}}},
			{"other group member, anonymous: member alias, no interests",
				Introduction{Kind: IntroOtherGroupMember, Scope: "g1", N: 2, ViewerTags: viewer}, anon,
				PublicProfile{Ref: "member:g1:2", Anonymous: true, Mode: mode, Tags: []string{}}},
			{"daily pick, anonymous: pick alias, shared interests only",
				Introduction{Kind: IntroDailyPicks, Scope: "p1", ViewerTags: viewer}, anon,
				PublicProfile{Ref: "pick:p1", Anonymous: true, Mode: mode, Tags: []string{"Jazz", "chess"}}},
			{"a kind with no rule shows nothing", Introduction{Kind: IntroductionKind(99), Scope: "x"}, anon,
				PublicProfile{Anonymous: true, Mode: mode, Tags: []string{}}},
		}
		for _, k := range []IntroductionKind{IntroNearby, IntroRandomPairing, IntroOtherGroupMember, IntroDailyPicks, IntroductionKind(99)} {
			cases = append(cases, struct {
				name string
				in   Introduction
				card PublicProfile
				want PublicProfile
			}{"a full card is never changed", Introduction{Kind: k, Scope: "s", N: 1, ViewerTags: viewer}, full, full})
		}
		for _, c := range cases {
			got := Introduce(c.card, c.in)
			if !reflect.DeepEqual(got, c.want) {
				t.Errorf("%s (mode %s):\n got  %+v\n want %+v", c.name, mode, got, c.want)
			}
			if c.card.Anonymous && c.in.Kind != IntroNearby && got.Ref == c.card.Ref {
				t.Errorf("%s: the card kept the member's own reference", c.name)
			}
		}
	}
}
