package main

import "testing"

func TestOutgoingDiallingRegions(t *testing.T) {
	for _, tc := range []struct{ input, region, want string }{
		{"07400123456", "GB", "+447400123456"},
		{"02079460958", "GB", "+442079460958"},
		{"2025550143", "US", "+12025550143"},
		{"12025550143", "US", "+12025550143"},
		{"0491570006", "AU", "+61491570006"},
		{"030901820", "DE", "+4930901820"},
		{"+12025550143", "GB", "+12025550143"},
		{"00442079460958", "US", "+442079460958"},
		{"+447400123456", "", "+447400123456"},
		{"07400123456", "", ""},
		{"5550143", "US", ""},
		{"999", "GB", ""},
		{"112", "GB", ""},
		{"911", "US", ""},
		{"000", "AU", ""},
		{"+999", "", ""},
		{"02079460958;ext=9", "GB", ""},
	} {
		got, ok := outgoingNumber(tc.input, tc.region)
		if got != tc.want || ok != (tc.want != "") {
			t.Errorf("outgoingNumber(%q, %q) = %q, %v; want %q", tc.input, tc.region, got, ok, tc.want)
		}
	}
}

func TestDiallingRegionNames(t *testing.T) {
	regions := diallingRegions()
	seen := make(map[string]bool, len(regions))
	for _, region := range regions {
		if region.Name == "" || seen[region.Code] {
			t.Fatalf("invalid dialling region: %+v", region)
		}
		seen[region.Code] = true
	}
	for _, code := range []string{"GB", "US", "AU", "DE", "IN"} {
		if !seen[code] {
			t.Errorf("missing dialling region %s", code)
		}
	}
}
