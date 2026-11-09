package users

import "sort"

// City is a place a member can explore: Nearby shows the people who live around
// its centre, from where the member really is, and nobody there sees them. The
// list is fixed in code, so a request can only name a city, never a place.
type City struct {
	Key  string
	Name string
	Lat  float64
	Lng  float64
}

// CityName is what a client is told about a city: a key and a name, and never
// the coordinates.
type CityName struct {
	Key  string `json:"key"`
	Name string `json:"name"`
}

// DefaultCities is the list members can explore.
func DefaultCities() []City {
	return []City{
		{"bangkok", "Bangkok", 13.7563, 100.5018},
		{"chiang-mai", "Chiang Mai", 18.7883, 98.9853},
		{"phuket", "Phuket", 7.8804, 98.3923},
		{"pattaya", "Pattaya", 12.9236, 100.8825},
		{"koh-samui", "Koh Samui", 9.5120, 100.0136},
		{"hua-hin", "Hua Hin", 12.5684, 99.9577},
		{"krabi", "Krabi", 8.0863, 98.9063},
		{"khon-kaen", "Khon Kaen", 16.4322, 102.8236},
		{"hat-yai", "Hat Yai", 7.0086, 100.4747},
		{"udon-thani", "Udon Thani", 17.4138, 102.7872},
		{"singapore", "Singapore", 1.3521, 103.8198},
		{"kuala-lumpur", "Kuala Lumpur", 3.1390, 101.6869},
		{"hong-kong", "Hong Kong", 22.3193, 114.1694},
		{"taipei", "Taipei", 25.0330, 121.5654},
		{"tokyo", "Tokyo", 35.6762, 139.6503},
		{"seoul", "Seoul", 37.5665, 126.9780},
		{"manila", "Manila", 14.5995, 120.9842},
		{"jakarta", "Jakarta", -6.2088, 106.8456},
		{"ho-chi-minh-city", "Ho Chi Minh City", 10.8231, 106.6297},
		{"hanoi", "Hanoi", 21.0278, 105.8342},
		{"mumbai", "Mumbai", 19.0760, 72.8777},
		{"delhi", "Delhi", 28.6139, 77.2090},
		{"dubai", "Dubai", 25.2048, 55.2708},
		{"london", "London", 51.5072, -0.1276},
		{"paris", "Paris", 48.8566, 2.3522},
		{"berlin", "Berlin", 52.5200, 13.4050},
		{"madrid", "Madrid", 40.4168, -3.7038},
		{"new-york", "New York", 40.7128, -74.0060},
		{"los-angeles", "Los Angeles", 34.0522, -118.2437},
		{"sydney", "Sydney", -33.8688, 151.2093},
	}
}

// SetCities replaces the list of cities; tests use it to put a city somewhere
// that no other test uses.
func (s *Service) SetCities(c []City) { s.cities = c }

func (s *Service) cityByKey(key string) (City, bool) {
	for _, c := range s.cities {
		if c.Key == key {
			return c, true
		}
	}
	return City{}, false
}

// Cities lists the cities a member can explore, by name.
func (s *Service) Cities() []CityName {
	out := make([]CityName, 0, len(s.cities))
	for _, c := range s.cities {
		out = append(out, CityName{Key: c.Key, Name: c.Name})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out
}

// viewpoint is where a search is made from: the member's own location, or a
// city's centre. Nil means "from where the member is".
type viewpoint struct {
	lat, lng *float64
}
