package main

import (
	"bufio"
	"net"
	"path/filepath"
	"testing"
)

func TestSyncSIPFirewall(t *testing.T) {
	for _, tc := range []struct {
		name, protocol, request, response string
		check, fail                       bool
	}{
		{"preflight", "udp", "check udp 5062\n", "OK\n", true, false},
		{"activation", "tls", "apply tcp 5062\n", "OK\n", false, false},
		{"rejected", "udp", "apply udp 5062\n", "ERROR\n", false, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			path := filepath.Join(t.TempDir(), "update.sock")
			listener, err := net.Listen("unix", path)
			if err != nil {
				t.Fatal(err)
			}
			defer listener.Close()
			request := make(chan string, 1)
			go func() {
				conn, err := listener.Accept()
				if err != nil {
					request <- ""
					return
				}
				defer conn.Close()
				line, _ := bufio.NewReader(conn).ReadString('\n')
				request <- line
				_, _ = conn.Write([]byte(tc.response))
			}()
			err = syncSIPFirewall(t.Context(), path, tc.protocol, 5062, tc.check)
			if (err != nil) != tc.fail {
				t.Errorf("firewall synchronization error = %v", err)
			}
			if got := <-request; got != tc.request {
				t.Errorf("sent %q, want %q", got, tc.request)
			}
		})
	}
}
