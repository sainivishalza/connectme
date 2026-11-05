package analytics

import (
	"strings"
	"testing"
)

func TestOnlyAllowedValuesPass(t *testing.T) {
	ok := []Event{
		{Name: "paywall_viewed", Source: "likes_you"},
		{Name: "plan_selected", Source: "plan_screen", Item: "gold"},
		{Name: "pack_selected", Source: "coin_shop", Item: "medium"},
		{Name: "upsell_dismissed", Source: "like_limit"},
		{Name: "paywall_viewed"},
	}
	for _, e := range ok {
		if err := Check(e); err != nil {
			t.Errorf("%+v refused: %v", e, err)
		}
	}
	bad := map[string]Event{
		"unknown event":      {Name: "message_sent"},
		"empty event":        {},
		"unknown source":     {Name: "paywall_viewed", Source: "chat_with_ana"},
		"free text in item":  {Name: "plan_selected", Item: "I feel lonely tonight"},
		"upper case item":    {Name: "plan_selected", Item: "Gold"},
		"item with an email": {Name: "plan_selected", Item: "a@b.com"},
		"item too long":      {Name: "plan_selected", Item: strings.Repeat("a", 33)},
		"item with a quote":  {Name: "plan_selected", Item: "x'; drop table"},
	}
	for name, e := range bad {
		if err := Check(e); err == nil {
			t.Errorf("%s: %+v was accepted", name, e)
		}
	}
}
