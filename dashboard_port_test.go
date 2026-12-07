package main

import (
	"net"
	"net/netip"
	"testing"
)

func TestDashboardStartupWithOccupiedPort(t *testing.T) {
	local := netip.MustParseAddr("127.0.0.1")
	blocker, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer blocker.Close()
	busy := blocker.Addr().(*net.TCPAddr).Port
	if busy >= 18443 && busy <= 18482 {
		t.Fatal("ephemeral Dashboard fixture port unexpectedly overlaps the fallback range")
	}
	ports := servicePorts{Web: busy, SIP: 18443}
	if _, _, _, err := listenDashboard(local, netip.Addr{}, ports, false); err == nil {
		t.Fatal("an existing installation silently changed its Dashboard port")
	}
	listener, _, got, err := listenDashboard(local, netip.Addr{}, ports, true)
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	if got <= 18443 || got > 18482 || listener.Addr().(*net.TCPAddr).Port != got {
		t.Fatalf("unexpected alternate Dashboard listener: %d", got)
	}
}
