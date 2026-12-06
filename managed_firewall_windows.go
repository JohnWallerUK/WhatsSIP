package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/Microsoft/go-winio"
	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/svc"
)

const firewallServiceName = "WhatsSIPFirewall"
const firewallPipe = `\\.\pipe\Waller.UK.WhatsSIP.Firewall`

type firewallRequest struct {
	Check    bool
	Settings firewallSettings
}

func managedFirewallEnabled() bool { return os.Getenv("WHATSSIP_MANAGED_FIREWALL") == "1" }

func checkManagedFirewall(ctx context.Context) error {
	if !managedFirewallEnabled() {
		return nil
	}
	return sendFirewallRequest(ctx, firewallRequest{Check: true})
}

func applyManagedFirewall(ctx context.Context, settings firewallSettings) error {
	if !managedFirewallEnabled() {
		return nil
	}
	return sendFirewallRequest(ctx, firewallRequest{Settings: settings})
}

func sendFirewallRequest(ctx context.Context, request firewallRequest) error {
	ctx, cancel := context.WithTimeout(ctx, 55*time.Second)
	defer cancel()
	conn, err := winio.DialPipeContext(ctx, firewallPipe)
	if err != nil {
		return errors.New("the WhatsSIP Windows Firewall service is unavailable")
	}
	defer conn.Close()
	deadline, _ := ctx.Deadline()
	if err := conn.SetDeadline(deadline); err != nil {
		return err
	}
	if err := json.NewEncoder(conn).Encode(request); err != nil {
		return fmt.Errorf("could not send the Windows Firewall settings: %w", err)
	}
	var ok bool
	if err := json.NewDecoder(io.LimitReader(conn, 32)).Decode(&ok); err != nil || !ok {
		return errors.New("the Windows Firewall service could not apply the WhatsSIP rules")
	}
	return nil
}

type windowsFirewallService struct{ program string }

func (s windowsFirewallService) Execute(_ []string, requests <-chan svc.ChangeRequest, statuses chan<- svc.Status) (bool, uint32) {
	statuses <- svc.Status{State: svc.StartPending}
	// The service account, administrators and SYSTEM may connect. go-winio
	// creates a local-only pipe and refuses remote named-pipe clients.
	listener, err := winio.ListenPipe(firewallPipe, &winio.PipeConfig{
		SecurityDescriptor: "D:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;GRGW;;;LS)",
	})
	if err != nil {
		log.Print(err)
		return true, 1
	}
	defer listener.Close()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	done := make(chan error, 1)
	go func() {
		for {
			conn, err := listener.Accept()
			if err != nil {
				done <- err
				return
			}
			s.handle(ctx, conn)
		}
	}()
	running := svc.Status{State: svc.Running, Accepts: svc.AcceptStop | svc.AcceptShutdown}
	statuses <- running
	for {
		select {
		case <-done:
			return true, 1
		case req := <-requests:
			switch req.Cmd {
			case svc.Interrogate:
				statuses <- running
			case svc.Stop, svc.Shutdown:
				statuses <- svc.Status{State: svc.StopPending}
				return false, 0
			}
		}
	}
}

func (s windowsFirewallService) handle(ctx context.Context, conn net.Conn) {
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(50 * time.Second))
	var request firewallRequest
	decoder := json.NewDecoder(io.LimitReader(conn, 4096))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(&request); err != nil {
		_ = json.NewEncoder(conn).Encode(false)
		return
	}
	err := error(nil)
	if !request.Check {
		err = s.apply(ctx, request.Settings)
	}
	if err != nil {
		log.Print(err)
	}
	_ = json.NewEncoder(conn).Encode(err == nil)
}

func (s windowsFirewallService) apply(ctx context.Context, f firewallSettings) error {
	if err := f.Ports.validate(); err != nil {
		return err
	}
	bind, err := localIP(f.Bind.String())
	if err != nil {
		return err
	}
	peer, err := localIP(f.Peer.String())
	if err != nil || bind.IsLoopback() != peer.IsLoopback() {
		return errors.New("invalid firewall peer")
	}
	if f.Protocol != "tls" && f.Protocol != "udp" {
		return errors.New("invalid SIP transport")
	}
	if _, err := dashboardSubnet(bind); err != nil {
		return err
	}
	var peers []string
	for _, addr := range f.Peers {
		if !addr.Is4() || !addr.IsPrivate() || addr == bind || addr == peer {
			return errors.New("invalid additional firewall peer")
		}
		if !slices.Contains(peers, addr.String()) {
			peers = append(peers, addr.String())
		}
	}
	if len(peers) > 20 || bind.IsLoopback() && len(peers) != 0 {
		return errors.New("invalid firewall peer list")
	}

	systemDir, err := windows.GetSystemDirectory()
	if err != nil {
		return err
	}
	exe, err := os.Executable()
	if err != nil {
		return err
	}
	script := filepath.Join(filepath.Dir(exe), "firewall.ps1")
	args := []string{"-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", script, "-Edition", "Personal"}
	if bind.IsLoopback() {
		args = append(args, "-Action", "Remove")
	} else {
		transport := "TCP"
		if f.Protocol == "udp" {
			transport = "UDP"
		}
		args = append(args, "-Action", "Install", "-Program", s.program, "-BindAddress", bind.String(),
			"-SipPeer", peer.String(), "-SipProtocol", transport,
			"-WebPort", strconv.Itoa(f.Ports.Web), "-SipPort", strconv.Itoa(f.Ports.SIP))
		if len(peers) != 0 {
			args = append(args, "-AdditionalSipPeerList", strings.Join(peers, ","))
		}
	}
	ctx, cancel := context.WithTimeout(ctx, 45*time.Second)
	defer cancel()
	if output, err := exec.CommandContext(ctx, filepath.Join(systemDir, "WindowsPowerShell", "v1.0", "powershell.exe"), args...).CombinedOutput(); err != nil {
		log.Printf("Could not apply Windows firewall rules: %v: %s", err, strings.TrimSpace(string(output)))
		return err
	}
	if err := updateWindowsDashboardShortcut(bind.String(), f.Ports.Web, f.AdminMode); err != nil {
		log.Printf("Could not update the Windows Dashboard shortcut: %v", err)
	}
	return nil
}

func updateWindowsDashboardShortcut(address string, port int, mode string) error {
	programs, err := windows.KnownFolderPath(windows.FOLDERID_CommonPrograms, 0)
	if err != nil {
		return err
	}
	return writeDashboardShortcut(filepath.Join(programs, "WhatsSIP"), address, port, mode)
}

func writeDashboardShortcut(directory, address string, port int, mode string) error {
	scheme := "http"
	if mode == "https" || mode == "https-mtls" {
		scheme = "https"
	}
	url := scheme + "://" + net.JoinHostPort(address, strconv.Itoa(port)) + "/"
	if err := os.MkdirAll(directory, 0755); err != nil {
		return err
	}
	file, err := os.CreateTemp(directory, ".dashboard-*.tmp")
	if err != nil {
		return err
	}
	defer os.Remove(file.Name())
	_, err = file.WriteString("[InternetShortcut]\r\nURL=" + url + "\r\n")
	closeErr := file.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	return os.Rename(file.Name(), filepath.Join(directory, "WhatsSIP Dashboard.url"))
}
