package main

import "testing"

func TestSelectSIPListeningAddress(t *testing.T) {
	bind, err := selectSIPListeningAddress("127.0.0.1", 5060)
	if err != nil || !bind.IsLoopback() {
		t.Fatalf("loopback device selected %v: %v", bind, err)
	}
	for _, invalid := range []string{"", "https://10.0.2.20", "192.0.2.12", "::1"} {
		if _, err := selectSIPListeningAddress(invalid, 5060); err == nil {
			t.Fatalf("accepted invalid device %q", invalid)
		}
	}
}
