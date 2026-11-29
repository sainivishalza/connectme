package users

import "testing"

func fullProfile() OwnProfile {
	return OwnProfile{
		DisplayName: "Sam",
		Photos:      []PhotoMeta{{ID: "1"}, {ID: "2"}, {ID: "3"}},
		Intro:       "hello",
		Bio:         "A bio that is comfortably longer than forty characters in total.",
		Tags:        []string{"a", "b", "c"},
		HasLocation: true,
		IDVerified:  true,
		Details:     Details{Goal: "friends", Kids: "open", Drinking: "social", Smoking: "never", Exercise: "often"},
		Prompts:     []PromptAnswer{{}, {}},
	}
}

func TestCompletenessListsEveryStepWithItsPointsAndWhetherItIsDone(t *testing.T) {
	empty := ComputeCompleteness(OwnProfile{})
	if len(empty.Steps) != 11 {
		t.Fatalf("expected 11 steps, got %d", len(empty.Steps))
	}
	want := []struct {
		key    string
		points int
	}{
		{"add_photo", 20}, {"add_name", 5}, {"add_more_photos", 5}, {"write_intro", 10}, {"write_bio", 10}, {"pick_interests", 10},
		{"set_goal", 10}, {"fill_lifestyle", 10}, {"answer_prompts", 10}, {"share_location", 5}, {"verify_id", 5},
	}
	total := 0
	for i, w := range want {
		s := empty.Steps[i]
		if s.Key != w.key || s.Points != w.points || s.Done {
			t.Errorf("step %d of an empty profile = %+v, want %s worth %d and not done", i, s, w.key, w.points)
		}
		total += s.Points
	}
	if total != 100 {
		t.Errorf("the steps are worth %d points, want 100", total)
	}
	if empty.Percent != 0 || len(empty.NextSteps) != 11 {
		t.Errorf("an empty profile: %d%%, %d next steps", empty.Percent, len(empty.NextSteps))
	}

	full := ComputeCompleteness(fullProfile())
	if full.Percent != 100 || len(full.NextSteps) != 0 {
		t.Errorf("a full profile: %d%%, next %v", full.Percent, full.NextSteps)
	}
	for _, s := range full.Steps {
		if !s.Done {
			t.Errorf("%s is not done on a full profile", s.Key)
		}
	}
}

func TestCompletenessStepsAgreeWithPercentAndNextSteps(t *testing.T) {
	cases := map[string]func(p *OwnProfile){
		"no name":              func(p *OwnProfile) { p.DisplayName = "" },
		"one photo only":       func(p *OwnProfile) { p.Photos = p.Photos[:1] },
		"no bio":               func(p *OwnProfile) { p.Bio = "short" },
		"two tags":             func(p *OwnProfile) { p.Tags = p.Tags[:2] },
		"no location, no ID":   func(p *OwnProfile) { p.HasLocation, p.IDVerified = false, false },
		"three lifestyle only": func(p *OwnProfile) { p.Details.Exercise, p.Details.Smoking = "", "" },
		"one prompt":           func(p *OwnProfile) { p.Prompts = p.Prompts[:1] },
		"nothing but a goal":   func(p *OwnProfile) { *p = OwnProfile{Details: Details{Goal: "casual"}} },
	}
	for name, change := range cases {
		p := fullProfile()
		change(&p)
		c := ComputeCompleteness(p)
		done, pending := 0, []string{}
		for _, s := range c.Steps {
			if s.Done {
				done += s.Points
			} else {
				pending = append(pending, s.Key)
			}
		}
		if done != c.Percent {
			t.Errorf("%s: the done steps add up to %d but percent is %d", name, done, c.Percent)
		}
		if len(pending) != len(c.NextSteps) {
			t.Errorf("%s: pending steps %v but next_steps %v", name, pending, c.NextSteps)
			continue
		}
		for i := range pending {
			if pending[i] != c.NextSteps[i] {
				t.Errorf("%s: pending steps %v but next_steps %v", name, pending, c.NextSteps)
			}
		}
	}
}
