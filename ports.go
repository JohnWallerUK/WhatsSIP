package main

import (
	"context"
	"errors"
	"net"
	"net/netip"
	"strconv"
	"syscall"
)

var errWebPortBusy = errors.New("The web port is unavailable.")
var errSIPPortBusy = errors.New("The SIP port is unavailable.")

type servicePorts struct {
	Web int
	SIP int
}

func (p servicePorts) validate() error {
	for _, port := range []int{p.Web, p.SIP} {
		if port < 1024 || port > 65535 || (port >= 17000 && port <= 17015) {
			return errors.New("Choose ports between 1024 and 65535, outside the audio range 17000–17015.")
		}
	}
	if p.Web == p.SIP {
		return errors.New("Web and SIP must use different ports.")
	}
	return nil
}

func (p servicePorts) checkAvailable(current servicePorts, address netip.Addr, sipProtocol string) error {
	return p.checkAvailableAt(current, address, address, sipProtocol)
}

func (p servicePorts) checkAvailableAt(current servicePorts, webAddress, sipAddress netip.Addr, sipProtocol string) error {
	if err := p.validate(); err != nil {
		return err
	}
	if p.Web != current.Web && p.Web == current.SIP {
		return errWebPortBusy
	}
	if p.SIP != current.SIP && p.SIP == current.Web {
		return errSIPPortBusy
	}
	if p.Web != current.Web {
		listener, err := net.Listen("tcp4", net.JoinHostPort(webAddress.String(), strconv.Itoa(p.Web)))
		if err != nil {
			return errWebPortBusy
		}
		defer listener.Close()
	}
	if p.SIP != current.SIP {
		target := net.JoinHostPort(sipAddress.String(), strconv.Itoa(p.SIP))
		if sipProtocol == "udp" {
			listener, err := net.ListenPacket("udp4", target)
			if err != nil {
				return errSIPPortBusy
			}
			defer listener.Close()
		} else {
			listener, err := net.Listen("tcp4", target)
			if err != nil {
				return errSIPPortBusy
			}
			defer listener.Close()
		}
	}
	return nil
}

func (p servicePorts) chooseLocalSIPPort(bind netip.Addr) (servicePorts, error) {
	listener, err := net.Listen("tcp4", net.JoinHostPort(bind.String(), strconv.Itoa(p.SIP)))
	if err == nil {
		listener.Close()
		return p, nil
	}
	if !errors.Is(err, syscall.EADDRINUSE) {
		return p, err
	}
	for port := 15061; port <= 15100; port++ {
		candidate := servicePorts{Web: p.Web, SIP: port}
		if err := candidate.checkAvailable(servicePorts{Web: p.Web}, bind, "tls"); err == nil {
			return candidate, nil
		}
	}
	return p, errors.New("SIP port 5060 is in use and no alternate SIP port between 15061 and 15100 is available")
}

func (p *adminPasswords) saveInitialPorts(ctx context.Context, ports servicePorts) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	next := p.values
	next.Ports = ports
	if err := p.persist(ctx, next); err != nil {
		return errors.New("could not save the alternate SIP port")
	}
	p.values = next
	return nil
}

func (p *adminPasswords) savePorts(ctx context.Context, current, requested servicePorts, password string) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	next := p.values
	if !next.matchesAdmin(password) {
		return errors.New("The current admin password is incorrect.")
	}
	if next.Ports != (servicePorts{}) && next.Ports != current {
		return errors.New("A port change is already waiting for restart.")
	}
	if err := checkManagedFirewall(ctx); err != nil {
		return err
	}
	next.Ports = requested
	if err := p.persist(ctx, next); err != nil {
		return errors.New("Could not save the port settings.")
	}
	p.values = next
	return nil
}

func dashboardSubnet(bind netip.Addr) (netip.Prefix, error) {
	if bind.IsLoopback() {
		return netip.MustParsePrefix("127.0.0.0/8"), nil
	}
	addresses, err := net.InterfaceAddrs()
	if err != nil {
		return netip.Prefix{}, err
	}
	for _, address := range addresses {
		prefix, err := netip.ParsePrefix(address.String())
		if err == nil && prefix.Addr() == bind {
			return prefix.Masked(), nil
		}
	}
	return netip.Prefix{}, errors.New("could not determine the dashboard LAN subnet")
}
