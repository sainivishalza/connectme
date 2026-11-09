package users

import (
	"regexp"
	"testing"
)

// The cities a member can explore are a fixed list in code, never something a
// request can supply, so a request cannot make the server search anywhere it
// likes.
func TestEveryExploreCityHasAUniqueKeyANameAndSaneCoordinates(t *testing.T) {
	cities := DefaultCities()
	if len(cities) < 20 {
		t.Fatalf("want a useful list of cities, got %d", len(cities))
	}
	key := regexp.MustCompile(`^[a-z]+(-[a-z]+)*$`)
	seen := map[string]bool{}
	for _, c := range cities {
		if !key.MatchString(c.Key) {
			t.Errorf("%q is not a lower-case key", c.Key)
		}
		if seen[c.Key] {
			t.Errorf("duplicate key %q", c.Key)
		}
		seen[c.Key] = true
		if c.Name == "" {
			t.Errorf("%s has no name", c.Key)
		}
		if c.Lat < -90 || c.Lat > 90 || c.Lng < -180 || c.Lng > 180 || (c.Lat == 0 && c.Lng == 0) {
			t.Errorf("%s has implausible coordinates %v, %v", c.Key, c.Lat, c.Lng)
		}
	}
	for _, want := range []string{"bangkok", "chiang-mai", "phuket"} {
		if !seen[want] {
			t.Errorf("the list should include %s", want)
		}
	}
}

func TestTheCityListIsInAlphabeticalOrderAndCarriesNamesOnly(t *testing.T) {
	s := &Service{}
	s.SetCities([]City{{"phuket", "Phuket", 7.88, 98.39}, {"bangkok", "Bangkok", 13.75, 100.5}, {"chiang-mai", "Chiang Mai", 18.78, 98.98}})
	got := s.Cities()
	want := []CityName{{"bangkok", "Bangkok"}, {"chiang-mai", "Chiang Mai"}, {"phuket", "Phuket"}}
	if len(got) != len(want) {
		t.Fatalf("got %v", got)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Errorf("position %d: got %v, want %v", i, got[i], want[i])
		}
	}
	if _, ok := s.cityByKey("bangkok"); !ok {
		t.Error("bangkok is known")
	}
	if _, ok := s.cityByKey("Bangkok"); ok {
		t.Error("keys are exact: Bangkok is not bangkok")
	}
	if _, ok := s.cityByKey(""); ok {
		t.Error("no key is not a city")
	}
}
