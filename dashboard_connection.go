package main

import (
	"bufio"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"fmt"
	"net"
	"net/netip"
	"os"
	"path/filepath"
	"strconv"
	"sync"
	"syscall"
	"time"
)

type dashboardConnection struct {
	mode          string
	certificates  string
	address       netip.Addr
	localAdmin    bool
	allowLoopback bool
	lanSubnet     netip.Prefix
	lanAddress    netip.Addr
	subnet        netip.Prefix
	ports         servicePorts
	sipProtocol   string
	savedDevices  *sipDevices
	backup        *backupManager
	updates       *updateMonitor
}

func (c dashboardConnection) webAddress(sipAddress netip.Addr) netip.Addr {
	if c.localAdmin {
		return netip.MustParseAddr("127.0.0.1")
	}
	return sipAddress
}

func listenDashboard(local, lan netip.Addr, ports servicePorts, allowFallback bool) (net.Listener, net.Listener, int, error) {
	listener, lanListener, err := openDashboardListeners(local, lan, ports.Web)
	if err == nil {
		return listener, lanListener, ports.Web, nil
	}
	if !allowFallback || !errors.Is(err, syscall.EADDRINUSE) {
		return nil, nil, 0, err
	}
	for port := 18443; port <= 18482; port++ {
		if port == ports.SIP || port == ports.Web {
			continue
		}
		listener, lanListener, err = openDashboardListeners(local, lan, port)
		if err == nil {
			return listener, lanListener, port, nil
		}
		if !errors.Is(err, syscall.EADDRINUSE) {
			return nil, nil, 0, err
		}
	}
	return nil, nil, 0, fmt.Errorf("no alternate Dashboard port is available between 18443 and 18482: %w", err)
}

func openDashboardListeners(local, lan netip.Addr, port int) (net.Listener, net.Listener, error) {
	address := net.JoinHostPort(local.String(), strconv.Itoa(port))
	listener, err := net.Listen("tcp", address)
	if err != nil {
		return nil, nil, dashboardListenerError{fmt.Errorf("dashboard listener failed on %s: %w", address, err)}
	}
	if !lan.IsValid() {
		return listener, nil, nil
	}
	address = net.JoinHostPort(lan.String(), strconv.Itoa(port))
	lanListener, err := net.Listen("tcp4", address)
	if err != nil {
		listener.Close()
		return nil, nil, dashboardListenerError{fmt.Errorf("LAN Dashboard listener failed on %s: %w", address, err)}
	}
	return listener, lanListener, nil
}

func (c dashboardConnection) canConfigureSIP() bool {
	return c.localAdmin || managedFirewallEnabled()
}

func (c dashboardConnection) checkPorts(ports servicePorts, sipAddress netip.Addr) error {
	current := c.ports
	if sipAddress != c.address {
		current.SIP = 0
		if !c.localAdmin {
			current.Web = 0
		}
	}
	if c.lanAddress.IsValid() && ports.Web != c.ports.Web {
		if err := ports.checkAvailableAt(servicePorts{SIP: ports.SIP}, c.lanAddress, sipAddress, c.sipProtocol); err != nil {
			return err
		}
	}
	return ports.checkAvailableAt(current, c.webAddress(sipAddress), sipAddress, c.sipProtocol)
}

func (c dashboardConnection) restorePorts(ports servicePorts, sipAddress netip.Addr, useFreePorts bool) (servicePorts, error) {
	nextWeb, nextSIP := 18443, 15061
	for {
		err := c.checkPorts(ports, sipAddress)
		if err == nil {
			return ports, nil
		}
		if !errors.Is(err, errWebPortBusy) && !errors.Is(err, errSIPPortBusy) {
			return servicePorts{}, err
		}
		if !useFreePorts {
			return servicePorts{}, fmt.Errorf("%w Select Use a free port if a saved port is busy, then choose the backup again and retry.", err)
		}
		if errors.Is(err, errWebPortBusy) {
			if nextWeb == ports.SIP {
				nextWeb++
			}
			if nextWeb > 18482 {
				return servicePorts{}, errors.New("No alternate Dashboard port is available between 18443 and 18482.")
			}
			ports.Web, nextWeb = nextWeb, nextWeb+1
		} else {
			if nextSIP == ports.Web {
				nextSIP++
			}
			if nextSIP > 15100 {
				return servicePorts{}, errors.New("No alternate SIP port is available between 15061 and 15100.")
			}
			ports.SIP, nextSIP = nextSIP, nextSIP+1
		}
	}
}

func (c dashboardConnection) tlsConfig() (*tls.Config, error) {
	switch c.mode {
	case "http":
		return nil, nil
	case "both", "https", "https-mtls":
	default:
		return nil, errors.New("invalid dashboard connection mode")
	}
	cert, err := tls.LoadX509KeyPair(filepath.Join(c.certificates, "server.crt"), filepath.Join(c.certificates, "server.key"))
	if err != nil {
		return nil, errors.New("The dashboard certificate or private key could not be loaded.")
	}
	config := &tls.Config{MinVersion: tls.VersionTLS12, Certificates: []tls.Certificate{cert}}
	if c.mode == "https-mtls" {
		pem, err := os.ReadFile(filepath.Join(c.certificates, "admin-ca.crt"))
		pool := x509.NewCertPool()
		if err != nil || !pool.AppendCertsFromPEM(pem) {
			return nil, errors.New("invalid admin CA")
		}
		config.ClientAuth, config.ClientCAs = tls.RequireAndVerifyClientCert, pool
	}
	return config, nil
}

func (c dashboardConnection) resolveTLS() (dashboardConnection, *tls.Config, error) {
	if c.mode != "" {
		config, err := c.tlsConfig()
		return c, config, err
	}

	c.mode = "both"
	config, err := c.tlsConfig()
	if err == nil {
		cert, parseErr := x509.ParseCertificate(config.Certificates[0].Certificate[0])
		now := time.Now()
		if parseErr == nil && !now.Before(cert.NotBefore) && !now.After(cert.NotAfter) {
			return c, config, nil
		}
	}
	c.mode = "http"
	return c, nil, nil
}

type bufferedDashboardConn struct {
	net.Conn
	reader *bufio.Reader
}

func (c bufferedDashboardConn) Read(p []byte) (int, error) {
	return c.reader.Read(p)
}

// dashboardListener identifies TLS records and preserves the inspected byte
// for the HTTP server. Classification is bounded independently of HTTP reads.
type dashboardListener struct {
	net.Listener
	tls   *tls.Config
	ready chan net.Conn
	done  chan struct{}
	once  sync.Once
}

func newDashboardListener(listener net.Listener, config *tls.Config) *dashboardListener {
	l := &dashboardListener{Listener: listener, tls: config, ready: make(chan net.Conn), done: make(chan struct{})}
	go l.dispatch()
	return l
}

func (l *dashboardListener) dispatch() {
	slots := make(chan struct{}, 32)
	for {
		select {
		case slots <- struct{}{}:
		case <-l.done:
			return
		}
		conn, err := l.Listener.Accept()
		if err != nil {
			_ = l.Close()
			return
		}
		go func() {
			defer func() { <-slots }()
			l.classify(conn)
		}()
	}
}

func (l *dashboardListener) classify(conn net.Conn) {
	reader := bufio.NewReader(conn)
	if err := conn.SetReadDeadline(time.Now().Add(2 * time.Second)); err != nil {
		_ = conn.Close()
		return
	}
	first, err := reader.Peek(1)
	if err != nil {
		_ = conn.Close()
		return
	}
	if err := conn.SetReadDeadline(time.Time{}); err != nil {
		_ = conn.Close()
		return
	}
	var classified net.Conn = bufferedDashboardConn{Conn: conn, reader: reader}
	if first[0] == 0x16 {
		classified = tls.Server(classified, l.tls)
	}
	select {
	case l.ready <- classified:
	case <-l.done:
		_ = classified.Close()
	}
}

func (l *dashboardListener) Accept() (net.Conn, error) {
	select {
	case conn := <-l.ready:
		return conn, nil
	case <-l.done:
		return nil, net.ErrClosed
	}
}

func (l *dashboardListener) Close() error {
	var err error
	l.once.Do(func() {
		close(l.done)
		err = l.Listener.Close()
	})
	return err
}
