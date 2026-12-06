package main

import (
	"bufio"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"net"
	"net/netip"
	"os"
	"path/filepath"
	"sync"
	"time"
)

type dashboardConnection struct {
	mode         string
	certificates string
	address      netip.Addr
	localAdmin   bool
	lanSubnet    netip.Prefix
	lanAddress   netip.Addr
	subnet       netip.Prefix
	ports        servicePorts
	sipProtocol  string
	savedDevices *sipDevices
	backup       *backupManager
}

func (c dashboardConnection) webAddress(sipAddress netip.Addr) netip.Addr {
	if c.localAdmin {
		return netip.MustParseAddr("127.0.0.1")
	}
	return sipAddress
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
