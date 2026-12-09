package main

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"time"
)

// A host helper owns the firewall. The application keeps its unprivileged
// container and waits for the rule before opening a SIP listener.
func syncSIPFirewall(ctx context.Context, path, protocol string, port int, checkOnly bool) error {
	if path == "" {
		return nil
	}
	transport := "tcp"
	if protocol == "udp" {
		transport = "udp"
	}
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	conn, err := (&net.Dialer{}).DialContext(ctx, "unix", path)
	if err != nil {
		return errors.New("could not connect to the SIP firewall service")
	}
	defer conn.Close()
	deadline, _ := ctx.Deadline()
	if err := conn.SetDeadline(deadline); err != nil {
		return err
	}
	action := "apply"
	if checkOnly {
		action = "check"
	}
	if _, err := fmt.Fprintf(conn, "%s %s %d\n", action, transport, port); err != nil {
		return errors.New("could not send the SIP firewall configuration")
	}
	reply, err := bufio.NewReader(io.LimitReader(conn, 16)).ReadString('\n')
	if err != nil || reply != "OK\n" {
		return errors.New("the SIP firewall service did not apply the requested port")
	}
	return nil
}
