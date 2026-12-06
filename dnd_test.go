package main

import (
	"strings"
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

func TestDNDTimeZoneSelection(t *testing.T) {
	for _, tc := range []struct{ configured, selected string }{
		{"", "Europe/London"},
		{"America/Toronto", "America/Toronto"},
		{"UTC", "UTC"},
	} {
		options := (dndSchedule{Zone: tc.configured}).TimeZones()
		var selected []string
		for _, option := range options {
			if option.Selected {
				selected = append(selected, option.Name)
			}
		}
		if len(selected) != 1 || selected[0] != tc.selected {
			t.Errorf("configured %q: selected %v, want %q", tc.configured, selected, tc.selected)
		}
	}
}

func TestDNDHistoryDisplaysScheduleZone(t *testing.T) {
	at := time.Date(2026, time.July, 1, 22, 0, 0, 0, time.UTC)
	account := dndSchedule{Zone: "Europe/London"}
	global := dndSchedule{Zone: "America/Toronto"}
	entry := dndHistoryEntry{At: at, Reason: "Scheduled Do Not Disturb"}
	if got := entry.DisplayTime(account, global); got != "2026-07-01 23:00 BST" {
		t.Errorf("account history time = %q", got)
	}
	entry.Reason = "All accounts · Scheduled Do Not Disturb"
	if got := entry.DisplayTime(account, global); got != "2026-07-01 18:00 EDT" {
		t.Errorf("global history time = %q", got)
	}
}

func TestDNDDashboardShowsSavedZoneAndManualOverride(t *testing.T) {
	var body strings.Builder
	err := dashboardTemplate.ExecuteTemplate(&body, "dndFields", dndSchedule{Zone: "Europe/London"})
	if err != nil {
		t.Fatal(err)
	}
	for _, expected := range []string{
		`<select name="zone" required>`,
		`<option value="Europe/London" selected>`,
		"Silence calls now (until turned off)",
		"Weekly quiet hours run automatically",
	} {
		if !strings.Contains(body.String(), expected) {
			t.Errorf("DND form missing %q", expected)
		}
	}
}
