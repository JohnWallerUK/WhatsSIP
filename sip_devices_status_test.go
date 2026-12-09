package main

import (
	"bytes"
	"net/netip"
	"strings"
	"testing"
	"time"
)

func TestSIPDeviceStatusesShowsAllConfiguredDevices(t *testing.T) {
	primary := netip.MustParseAddr("192.168.50.10")
	extra := netip.MustParseAddr("192.168.50.20")
	unassigned := netip.MustParseAddr("192.168.50.30")
	shared := &registrar{peer: primary, user: "6001", approvedPeers: []netip.Addr{extra, unassigned}, bindingExpiry: time.Now().Add(time.Hour)}
	p := &adminPasswords{routes: map[string]*registrar{
		"one":   {peer: extra, user: "6002", bindingExpiry: time.Now().Add(time.Hour)},
		"two":   {peer: extra, user: "6003", bindingExpiry: time.Now().Add(-time.Hour)},
		"three": {peer: primary, user: "6004"},
	}}
	rows := p.sipDeviceStatuses(shared)
	if len(rows) != 3 || !rows[0].Primary || rows[0].IP != primary.String() || rows[0].State != "Registered" || len(rows[0].Extensions) != 2 || rows[1].IP != extra.String() || rows[1].State != "Registered" || len(rows[1].Extensions) != 2 || rows[1].Extensions[0].State != "Registered" || rows[1].Extensions[1].State != "Waiting for registration" || rows[2].State != "No SIP extension assigned" || len(rows[2].Extensions) != 0 {
		t.Fatalf("unexpected device rows %+v", rows)
	}
	// The table must render on non-managed Docker installations as well.
	var buf bytes.Buffer
	if err := dashboardTemplate.Execute(&buf, dashboardView{SIPAddress: "192.168.50.5:5060", SIPDeviceStatuses: rows}); err != nil {
		t.Fatal(err)
	}
	for _, part := range []string{"Configured SIP devices", "192.168.50.10", "192.168.50.20", "192.168.50.30", "Extension 6001", "Extension 6002", "Extension 6003", "No SIP extension assigned", "Docker configuration"} {
		if !strings.Contains(buf.String(), part) {
			t.Fatalf("missing device detail %q", part)
		}
	}
}
