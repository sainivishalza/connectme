package integration

import "testing"

// Every test here picks its search area with randomBase. It must stay in the
// integration suite's part of the planet (latitude 0 and up), or it can land
// near rows another package's tests left in the shared database.
func TestRandomBaseStaysInTheIntegrationPartOfThePlanet(t *testing.T) {
	for i := 0; i < 2000; i++ {
		if lat, lng := randomBase(); lat < 0 || lat >= 45 || lng < -170 || lng >= 170 {
			t.Fatalf("randomBase gave %.2f, %.2f: outside the integration suite's area", lat, lng)
		}
	}
}
