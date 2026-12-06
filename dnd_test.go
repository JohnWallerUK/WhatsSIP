package main

import (
	"testing"
	"time"
)

func TestDNDSchedule(t *testing.T) {
	schedule := dndSchedule{
		Zone:     "Europe/London",
		Weekly:   "Mon,Wed 22:00 07:00",
		Calendar: "ring 2026-12-08T04:00 2026-12-08T05:00\nquiet 2026-12-08T04:30 2026-12-08T04:45",
	}
	if err := schedule.validate(); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct{ at, reason string }{
		{"2026-12-07T21:59", ""},
		{"2026-12-07T22:00", "Scheduled Do Not Disturb"},
		{"2026-12-08T03:59", "Scheduled Do Not Disturb"},
		{"2026-12-08T04:00", ""},
		{"2026-12-08T04:30", "Calendar Do Not Disturb"},
		{"2026-12-08T04:45", ""},
		{"2026-12-08T05:00", "Scheduled Do Not Disturb"},
		{"2026-12-08T07:00", ""},
		{"2026-12-08T22:00", ""},
	} {
		at, err := time.Parse(dndDateTime, tc.at)
		if err != nil {
			t.Fatal(err)
		}
		if reason := schedule.reason(at); reason != tc.reason {
			t.Errorf("%s: got %q, want %q", tc.at, reason, tc.reason)
		}
	}
	during, _ := time.Parse(dndDateTime, "2026-12-08T04:10")
	schedule.Until = during.Add(time.Minute)
	if got := schedule.reason(during); got != "Temporary Do Not Disturb" {
		t.Errorf("temporary override: %q", got)
	}
	if got := schedule.reason(schedule.Until); got != "" {
		t.Errorf("expired temporary override: %q", got)
	}
	schedule.Manual = true
	if got := schedule.reason(during); got != "Manual Do Not Disturb" {
		t.Errorf("manual override: %q", got)
	}
}

func TestDNDRejectsInvalidSchedules(t *testing.T) {
	for _, schedule := range []dndSchedule{
		{Zone: "Local"},
		{Weekly: "Funday 22:00 07:00"},
		{Weekly: "Mon 22:00 22:00"},
		{Calendar: "quiet 2026-12-08T04:00 2026-12-07T05:00"},
		{Calendar: "quiet 2026-03-29T01:30 2026-03-29T03:00"},
	} {
		if err := schedule.validate(); err == nil {
			t.Errorf("accepted invalid schedule %+v", schedule)
		}
	}
}

func TestDNDAllAccounts(t *testing.T) {
	at, err := time.Parse(dndDateTime, "2026-12-08T04:00")
	if err != nil {
		t.Fatal(err)
	}
	values := passwordValues{DND: map[string]dndSchedule{
		allAccountsDND: {Weekly: "Mon 22:00 07:00"},
		"first":        {Manual: true},
	}}
	for _, account := range []string{"first", "second"} {
		if got := values.silenceReason(account, at); got != "All accounts · Scheduled Do Not Disturb" {
			t.Errorf("%s: %q", account, got)
		}
	}
	at = at.Add(4 * time.Hour)
	if got := values.silenceReason("first", at); got != "Manual Do Not Disturb" {
		t.Errorf("first account override: %q", got)
	}
	if got := values.silenceReason("second", at); got != "" {
		t.Errorf("second account should ring: %q", got)
	}
}
