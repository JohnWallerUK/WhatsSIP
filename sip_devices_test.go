package main

import (
	"net/netip"
	"testing"

	"github.com/emiago/sipgo/sip"
)

type registrarTestTx struct {
	sip.ServerTransaction
	last int
}

func (tx *registrarTestTx) Respond(res *sip.Response) error {
	tx.last = res.StatusCode
	return nil
}

func TestSIPDevicesIsolation(t *testing.T) {
	first := netip.MustParseAddr("192.168.0.30")
	second := netip.MustParseAddr("192.168.0.31")
	shared := &registrar{peer: first, approvedPeers: []netip.Addr{second}, user: "6001"}
	settings := &adminPasswords{values: passwordValues{AccountSIP: map[string]accountSIP{
		"account-two": {User: "6002", PeerIP: second.String()},
	}}}
	settings.initializeRoutes(shared)
	for _, tc := range []struct {
		user   string
		source netip.Addr
		want   int
	}{
		{"6001", first, 401}, {"6001", second, 0},
		{"6002", first, 0}, {"6002", second, 401},
	} {
		req := sip.NewRequest(sip.REGISTER, sip.Uri{Host: "whatssip.local"})
		req.AppendHeader(&sip.ToHeader{Address: sip.Uri{User: tc.user, Host: "whatssip.local"}})
		req.SetSource(netip.AddrPortFrom(tc.source, 5060).String())
		tx := new(registrarTestTx)
		settings.register(shared, req, tx)
		if tx.last != tc.want {
			t.Errorf("register %s from %s: got %d want %d", tc.user, tc.source, tx.last, tc.want)
		}
	}
	dialogs := &sipDialogPeers{registrar: shared}
	dialogs.active.Store("dialog", second)
	hits := 0
	handler := dialogs.middleware(func(*sip.Request, sip.ServerTransaction) { hits++ })
	for _, source := range []netip.Addr{first, second} {
		req := sip.NewRequest(sip.BYE, sip.Uri{Host: "whatssip.local"})
		id := sip.CallIDHeader("dialog")
		req.AppendHeader(&id)
		req.SetSource(netip.AddrPortFrom(source, 5060).String())
		handler(req, nil)
	}
	if hits != 1 {
		t.Fatalf("expected only the correct dialog peer to pass, got %d", hits)
	}
}
