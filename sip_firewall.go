package main

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"net/netip"
	"strings"
	"time"
)

// A host helper owns the firewall. The application keeps its unprivileged
// container and waits for the rule before opening a SIP listener.
func syncSIPFirewall(ctx context.Context, path, protocol string, port int, checkOnly bool) error {
	return sendSIPFirewall(ctx, path, protocol, port, checkOnly, "")
}

func (c dashboardConnection) syncDeviceFirewall(ctx context.Context, protocol string, port int, checkOnly bool, bind, peer netip.Addr, extra []netip.Addr) error {
	if !c.managedHostFirewall {
		return syncSIPFirewall(ctx, c.firewallSocket, protocol, port, checkOnly)
	}
	if bind != c.address {
		return errors.New("The Docker host SIP listening address is fixed.")
	}
	addresses := []string{bind.String(), peer.String()}
	for _, p := range extra {
		addresses = append(addresses, p.String())
	}
	return sendSIPFirewall(ctx, c.firewallSocket, protocol, port, checkOnly, strings.Join(addresses, " "))
}

func sendSIPFirewall(ctx context.Context, path, protocol string, port int, checkOnly bool, devices string) error {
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
	if devices != "" {
		action += "-devices"
		devices = " " + devices
	}
	if _, err := fmt.Fprintf(conn, "%s %s %d%s\n", action, transport, port, devices); err != nil {
		return errors.New("could not send the SIP firewall configuration")
	}
	reply, err := bufio.NewReader(io.LimitReader(conn, 16)).ReadString('\n')
	if err != nil || reply != "OK\n" {
		return errors.New("the SIP firewall service did not accept the requested SIP configuration")
	}
	return nil
}
