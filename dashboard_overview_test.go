package main

import (
	"bytes"
	"strings"
	"testing"
	"time"
)

func TestDashboardSectionForFormResult(t *testing.T) {
	for _, tc := range []struct{ path, dnd, want string }{
		{"/", "", "overview"}, {"/callers", "", "callers"}, {"/blocked-callers", "", "callers"},
		{"/call-policy", "", "callers"}, {"/account-sip", "", "pairing"}, {"/account-name", "", "pairing"}, {"/shared-line", "", "sip-setup"}, {"/pair", "", "pairing"},
		{"/dnd", "all", "dnd-all"}, {"/dnd", "account1", "pairing"}, {"/outgoing", "", "outgoing"},
		{"/sip-devices", "", "sip-setup"}, {"/password", "", "passwords"}, {"/ports", "", "connection"},
		{"/restore", "", "backup"}, {"/backup", "", "backup"}, {"/updates/check", "", "updates"},
		{"/updates/install", "", "updates"}, {"/updates/settings", "", "updates"},
	} {
		if got := dashboardSection(tc.path, tc.dnd); got != tc.want {
			t.Errorf("%s: got %s, want %s", tc.path, got, tc.want)
		}
	}
}
func TestOverviewReflectsLinkedAccountsAndDND(t *testing.T) {
	rows := []accountStatus{{Number: 1, liveStatus: liveStatus{WhatsApp: "Connected"}}, {Number: 2, liveStatus: liveStatus{WhatsApp: "Disconnected", Hidden: true}, DND: dndSchedule{Manual: true}}}
	now := time.Date(2026, 12, 9, 12, 0, 0, 0, time.UTC)
	if linkedAccountCount(rows) != 1 || dndOverview(dndSchedule{}, rows, now) != "Off" {
		t.Fatal("hidden account incorrectly affected overview")
	}
	rows[0].DND.Manual = true
	if dndOverview(dndSchedule{}, rows, now) != "On for some" {
		t.Fatal("account do not disturb was omitted")
	}
	if dndOverview(dndSchedule{Manual: true}, rows, now) != "On for all" {
		t.Fatal("global do not disturb was omitted")
	}
	var buf bytes.Buffer
	view := dashboardView{Version: "0.1.50-1", Accounts: rows, InitialView: "updates", DNDOverview: "Off", CanBackup: true, SIPAddress: "192.168.50.10:5060"}
	if err := dashboardTemplate.Execute(&buf, view); err != nil {
		t.Fatal(err)
	}
	html := buf.String()
	if strings.Count(html, "WhatsSIP v0.1.50-1") != 1 {
		t.Fatal("version should be displayed only once")
	}
	for _, part := range []string{`data-initial-view="updates"`, `data-dashboard-view="overview"`, `data-dashboard-view="updates"`, `data-dashboard-view="backup"`, `data-dashboard-view="sip-setup"`, `1 linked account`, `SIP server 192.168.50.10:5060`, `docs/SETUP.md#6-configure-a-desk-phone-or-softphone`, `action="/restore"`, `action="/backup"`} {
		if !strings.Contains(html, part) {
			t.Errorf("missing %s", part)
		}
	}
}

func TestDashboardNoticesAreScopedToOrigin(t *testing.T) {
	for _, tc := range []struct{ initial, message, tag string }{
		{"updates", "All caught up!", ""}, {"updates", "Ring ring! Update available.", "v0.2.0-1"},
		{"pairing", "Dedicated SIP credentials saved.", ""}, {"account-rules-example", "Could not save caller rules.", ""},
		{"sip-setup", "Shared SIP line disabled.", ""}, {"outgoing", "Outgoing calls saved.", ""},
	} {
		var buf bytes.Buffer
		view := dashboardView{InitialView: tc.initial, Message: tc.message, AvailableUpdate: tc.tag, CanScheduleUpdates: true, CanBackup: true}
		if err := dashboardTemplate.Execute(&buf, view); err != nil {
			t.Fatal(err)
		}
		if !strings.Contains(buf.String(), `data-notice-view="`+tc.initial+`"`) || !strings.Contains(buf.String(), tc.message) {
			t.Fatalf("missing scoped feedback for %s", tc.initial)
		}
	}
}
