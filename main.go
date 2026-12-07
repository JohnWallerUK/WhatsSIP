package main

import (
	"context"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"log"
	"log/slog"
	"net"
	"net/http"
	"net/netip"
	"os"
	"os/signal"
	"path/filepath"
	"regexp"
	"runtime"
	"strconv"
	"sync"
	"syscall"
	"time"

	"github.com/emiago/diago"
	"github.com/emiago/diago/media"
	"github.com/emiago/sipgo"
	"github.com/emiago/sipgo/sip"
	"go.mau.fi/whatsmeow"
	wastore "go.mau.fi/whatsmeow/store"
	"go.mau.fi/whatsmeow/store/sqlstore"
	"go.mau.fi/whatsmeow/types"
	"go.mau.fi/whatsmeow/types/events"
	"google.golang.org/protobuf/proto"
)

var digits = regexp.MustCompile(`^[0-9]{1,20}$`)

func secret(dir, name string) (string, error) {
	data, err := os.ReadFile(filepath.Join(dir, name))
	if err != nil {
		return "", err
	}
	return decodeStoredSecret(data)
}

func localIP(raw string) (netip.Addr, error) {
	addr, err := netip.ParseAddr(raw)
	if err != nil || !addr.Is4() || !(addr.IsPrivate() || addr.IsLoopback()) {
		return netip.Addr{}, errors.New("IPv4 loopback or private address required")
	}
	return addr, nil
}

var errRestartRequested = errors.New("restart requested")

type sipListenerError struct {
	address  string
	protocol string
	cause    error
}

func (e *sipListenerError) Error() string {
	return fmt.Sprintf("SIP listener failed on %s (%s): %v", e.address, e.protocol, e.cause)
}

func (e *sipListenerError) Unwrap() error { return e.cause }

type dashboardListenerError struct{ error }

func (e dashboardListenerError) Unwrap() error { return e.error }

func main() {
	log.SetFlags(0)
	slog.SetDefault(slog.New(sipDiagnostics{enabled: os.Getenv("WHATSSIP_SIP_DIAGNOSTICS") == "1"}))
	log.SetOutput(os.Stderr)
	handled, err := runPlatformService()
	if err != nil {
		log.Fatal(err)
	}
	if handled {
		return
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	if err := run(ctx); errors.Is(err, errRestartRequested) {
		if ctx.Err() != nil {
			return
		}
		if runtime.GOOS == "linux" && os.Getenv("WHATSSIP_SYSTEMD_RESTART") == "1" {
			os.Exit(75)
		}
		executable, err := os.Executable()
		if err != nil {
			log.Fatal("could not locate WhatsSIP executable")
		}
		if err := restartProcess(executable, os.Args, os.Environ()); err != nil {
			log.Fatal("could not restart WhatsSIP")
		}
	} else if err != nil {
		log.Fatal(err)
	}
}

func run(ctx context.Context) error {
	webPort := os.Getenv("WHATSSIP_WEB_PORT")
	if webPort == "" {
		webPort = "8443"
	}
	sipPort := 5060
	if raw := os.Getenv("WHATSSIP_SIP_PORT"); raw != "" {
		var err error
		sipPort, err = strconv.Atoi(raw)
		if err != nil {
			return errors.New("invalid WHATSSIP_SIP_PORT")
		}
	}
	if root := os.Getenv("WHATSSIP_DATA_DIR"); root != "" {
		return runWithPaths(ctx, filepath.Join(root, "secrets"), filepath.Join(root, "config"),
			filepath.Join(root, "tls"), filepath.Join(root, "state", "session.db"), sipPort, webPort)
	}
	return runWithPaths(ctx, "/run/secrets", "/run/config", "/run/tls", "/var/lib/whatssip/session.db", sipPort, webPort)
}

func runWithPaths(ctx context.Context, secrets, config, certificates, state string, sipPort int, adminPort string) error {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	bind, err := localIP(os.Getenv("WHATSSIP_BIND"))
	if err != nil {
		return errors.New("WHATSSIP_BIND must be a local private IPv4 address without a port; set the web and SIP ports separately")
	}
	peerAddress := os.Getenv("WHATSSIP_SIP_PEER_IP")
	if peerAddress == "" {
		peerAddress = os.Getenv("WHATSSIP_FRITZ_IP")
	}
	peer, err := localIP(peerAddress)
	if err != nil {
		return errors.New("WHATSSIP_SIP_PEER_IP must be a private IPv4 address without a port")
	}
	user := os.Getenv("WHATSSIP_SIP_USER")
	if !digits.MatchString(user) {
		return errors.New("SIP user must be a numeric extension")
	}
	key, err := secret(secrets, "session-key")
	rawKey, decodeErr := hex.DecodeString(key)
	if err != nil || decodeErr != nil || len(rawKey) != 32 {
		return errors.New("session key must be 32 bytes in hex")
	}

	var sipTLS *tls.Config
	protocol, secureRTP := "tls", 1
	switch os.Getenv("WHATSSIP_SIP_MODE") {
	case "", "tls":
		sipCertPath := filepath.Join(certificates, "sip-server.crt")
		sipKeyPath := filepath.Join(certificates, "sip-server.key")
		_, certErr := os.Stat(sipCertPath)
		_, keyErr := os.Stat(sipKeyPath)
		if os.IsNotExist(certErr) && os.IsNotExist(keyErr) {
			sipCertPath = filepath.Join(certificates, "server.crt")
			sipKeyPath = filepath.Join(certificates, "server.key")
		}
		cert, err := tls.LoadX509KeyPair(sipCertPath, sipKeyPath)
		if err != nil {
			return errors.New("invalid SIP certificate or key")
		}
		sipTLS = &tls.Config{MinVersion: tls.VersionTLS12, MaxVersion: tls.VersionTLS12, Certificates: []tls.Certificate{cert}}
	case "udp-lab":
		protocol, secureRTP = "udp", 0
	default:
		return errors.New("invalid SIP mode")
	}

	restrictNewFiles()
	if err := activateRestore(state, config); err != nil {
		return errors.New("could not activate the staged WhatsSIP restore")
	}
	db, err := openSessionDB(state, key)
	if err != nil {
		return errors.New("could not open session database")
	}
	db.SetMaxOpenConns(1)
	defer db.Close()
	if err := db.PingContext(ctx); err != nil {
		return fmt.Errorf("could not initialise encrypted session database: %w", err)
	}
	if err := restoreCallerFiles(ctx, db, config); err != nil {
		return fmt.Errorf("could not finish restoring the caller lists: %w", err)
	}
	listPath := filepath.Join(config, "allowlist.json")
	identities, err := loadAllowList(listPath)
	blockPath := filepath.Join(config, "blocklist.json")
	blocked, blockErr := loadAllowList(blockPath)
	if blockErr != nil {
		log.Print("Invalid block list; forwarding disabled until corrected.")
	}
	callers := &allowedCallers{blocked: &allowedCallers{path: blockPath, entries: blocked, invalid: blockErr != nil}, path: listPath, entries: identities, invalid: err != nil}
	if err != nil {
		log.Print("Invalid allow list; forwarding disabled until corrected.")
	}

	linuxSetup := runtime.GOOS == "linux" && os.Getenv("WHATSSIP_DEBIAN_SETUP") == "1"
	sipPassword, _ := secret(secrets, "sip-password")
	if linuxSetup && sipPassword == "" {
		sipPassword = rand.Text()
	}
	adminPassword, _ := secret(secrets, "admin-password")
	setupCode, _ := secret(secrets, "admin-setup-code")
	if adminPassword == "" {
		adminPassword = setupCode
	}
	newLinuxSetup := linuxSetup && adminPassword == ""
	if newLinuxSetup {
		adminPassword = rand.Text()
	}
	passwords, err := loadAdminPasswordsForSetup(ctx, db, filepath.Join(config, "credentials.json"), user, adminPassword, sipPassword, newLinuxSetup)
	if err != nil {
		return errors.New("could not load encrypted admin settings")
	}

	passwords.beginSetup(setupCode, filepath.Join(secrets, "admin-setup-code"))
	if runtime.GOOS == "windows" || linuxSetup {
		if setupCode != "" && !passwords.setupPending() {
			if err := os.Remove(filepath.Join(secrets, "admin-setup-code")); err != nil && !os.IsNotExist(err) {
				log.Print("Could not remove the used Dashboard setup credential.")
			}
		}
		if err := os.Remove(filepath.Join(secrets, "sip-password")); err != nil && !os.IsNotExist(err) {
			log.Print("Could not remove the initial SIP password file.")
		}
	}
	savedDevices := passwords.snapshot().SIPDevices
	peersSetting := os.Getenv("WHATSSIP_ADDITIONAL_SIP_PEERS")
	if savedDevices != nil {
		if runtime.GOOS == "windows" && managedFirewallEnabled() && savedDevices.Bind != "" {
			bind, err = localIP(savedDevices.Bind)
		} else {
			bind, err = savedDevices.bindAddress(bind)
		}
		if err != nil {
			return err
		}
		peer, _, err = savedDevices.resolve(bind)
		if err != nil {
			return err
		}
		peersSetting = savedDevices.Additional
	}
	webPort, err := strconv.Atoi(adminPort)
	if err != nil {
		return errors.New("invalid WHATSSIP_WEB_PORT")
	}
	ports := servicePorts{Web: webPort, SIP: sipPort}
	savedPorts := passwords.snapshot().Ports
	if savedPorts != (servicePorts{}) {
		ports = savedPorts
	}
	if err := ports.validate(); err != nil {
		return err
	}
	saveLocalSIPPort := false
	if runtime.GOOS == "linux" && os.Getenv("WHATSSIP_SYSTEMD_RESTART") == "1" &&
		savedPorts == (servicePorts{}) && ports.SIP == 5060 && bind.IsLoopback() && protocol == "tls" {
		original := ports.SIP
		ports, err = ports.chooseLocalSIPPort(bind)
		if err != nil {
			return err
		}
		saveLocalSIPPort = ports.SIP != original
	}
	sipPort, adminPort = ports.SIP, strconv.Itoa(ports.Web)
	windowsManaged := runtime.GOOS == "windows" && managedFirewallEnabled()
	configuredBind, configuredPeer, configuredPeers := bind, peer, peersSetting
	var networkChanges <-chan time.Time
	var activeNetwork netip.Prefix
	if windowsManaged && !configuredBind.IsLoopback() {
		bind, activeNetwork = windowsSIPNetwork(configuredBind, configuredPeer, sipPort)
		if bind.IsLoopback() {
			peer, peersSetting = bind, ""
			log.Print("SIP device network is unavailable. WhatsSIP is listening locally.")
		}
		ticker := time.NewTicker(5 * time.Second)
		defer ticker.Stop()
		networkChanges = ticker.C
	}
	connection := dashboardConnection{address: bind, localAdmin: linuxSetup}
	webAddress := connection.webAddress(bind)
	subnet, err := dashboardSubnet(webAddress)
	if err != nil {
		return err
	}

	var lanAddress netip.Addr
	var lanSubnet netip.Prefix
	var lanTLS *tls.Config
	if linuxSetup {
		lanAddress = defaultAdminLANAddress()
		if !lanAddress.IsValid() && bind.IsPrivate() {
			lanAddress = bind
		}
		if lanAddress.IsValid() {
			lanSubnet, err = dashboardSubnet(lanAddress)
			if err != nil {
				return err
			}
			lanTLS, err = lanDashboardTLS(certificates, lanAddress)
			if err != nil {
				return fmt.Errorf("could not prepare the LAN Dashboard certificate: %w", err)
			}
		}
	}
	debianService := linuxSetup && runtime.GOOS == "linux" && os.Getenv("WHATSSIP_SYSTEMD_RESTART") == "1"
	var lanListenAddress netip.Addr
	if lanTLS != nil {
		lanListenAddress = lanAddress
	}
	originalWebPort := ports.Web
	listener, lanListener, webPort, err := listenDashboard(webAddress, lanListenAddress, ports, debianService && savedPorts == (servicePorts{}) && ports.Web == 8443)
	if err != nil {
		return err
	}
	defer listener.Close()
	if lanListener != nil {
		lanListener = tls.NewListener(lanListener, lanTLS)
		defer lanListener.Close()
	}
	var windowsLocalDashboard net.Listener
	if windowsManaged && !webAddress.IsLoopback() {
		windowsLocalDashboard, err = net.Listen("tcp4", net.JoinHostPort("127.0.0.1", strconv.Itoa(webPort)))
		if err != nil {
			return dashboardListenerError{fmt.Errorf("local dashboard listener failed: %w", err)}
		}
		defer windowsLocalDashboard.Close()
	}
	ports.Web, adminPort = webPort, strconv.Itoa(webPort)
	saveLocalWebPort := webPort != originalWebPort
	connection = dashboardConnection{localAdmin: linuxSetup, allowLoopback: windowsManaged, lanAddress: lanAddress, lanSubnet: lanSubnet, mode: os.Getenv("WHATSSIP_ADMIN_MODE"), certificates: certificates, address: bind, subnet: subnet, ports: ports, sipProtocol: protocol, savedDevices: savedDevices, backup: &backupManager{db: db, state: state, config: config, key: key, user: user, settings: passwords}}
	connection.updates = &updateMonitor{passwords: passwords, wake: make(chan struct{}, 1)}
	connection, adminTLS, err := connection.resolveTLS()
	if err != nil {
		return err
	}

	store := sqlstore.NewWithDB(db, "sqlite3", nil)
	if err := store.Upgrade(ctx); err != nil {
		return errors.New("could not upgrade encrypted session database")
	}
	devices, err := store.GetAllDevices(ctx)
	if err != nil {
		return errors.New("could not load encrypted device")
	}

	peerTLS := &tls.Config{MinVersion: tls.VersionTLS12, MaxVersion: tls.VersionTLS12}
	if protocol == "tls" {
		trusted, readErr := os.ReadFile(filepath.Join(certificates, "sip-peer-ca.crt"))
		if os.IsNotExist(readErr) {
			trusted, readErr = os.ReadFile(filepath.Join(certificates, "fritz-ca.crt"))
		}
		switch {
		case readErr == nil:
			peerTLS.RootCAs = x509.NewCertPool()
			if !peerTLS.RootCAs.AppendCertsFromPEM(trusted) {
				return errors.New("invalid SIP peer CA")
			}
		case !os.IsNotExist(readErr):
			return errors.New("could not read SIP peer CA")
		}
	}
	ua, err := sipgo.NewUA(sipgo.WithUserAgent("WhatsSIP"), sipgo.WithUserAgenTLSConfig(peerTLS))
	if err != nil {
		return errors.New("could not initialize SIP")
	}
	defer ua.Close()
	server, err := sipgo.NewServer(ua, sipgo.WithServerLogger(slog.Default()))
	if err != nil {
		return errors.New("could not initialize SIP server")
	}
	approvedPeers, err := parseApprovedPeers(peersSetting, peer, bind)
	if err != nil {
		return err
	}
	if connection.canConfigureSIP() {
		if windowsManaged && bind.IsLoopback() && !configuredBind.IsLoopback() {
			connection.backup.activeDevices = &sipDevices{Bind: configuredBind.String(), Default: configuredPeer.String(), Additional: configuredPeers}
		} else {
			connection.backup.activeDevices = snapshotSIPDevices(bind, peer, approvedPeers)
		}
	}
	registry := &registrar{approvedPeers: approvedPeers, listenAddress: net.JoinHostPort(bind.String(), strconv.Itoa(sipPort)), peer: peer, user: user, protocol: protocol}
	if saved := passwords.snapshot(); saved.SIPUser != "" {
		registry.applyPassword(saved)
	}
	passwords.initializeRoutes(registry)
	server.OnRegister(func(req *sip.Request, tx sip.ServerTransaction) {
		passwords.register(registry, req, tx)
	})
	dialogPeers := &sipDialogPeers{registrar: registry}
	media.RTPPortStart, media.RTPPortEnd = 17000, 17015
	phone := diago.NewDiago(ua, diago.WithServer(server),
		diago.WithTransport(diago.Transport{Transport: protocol, BindHost: bind.String(), BindPort: sipPort, TLSConf: sipTLS, MediaSRTP: secureRTP, TLSURINoSIPS: true, RewriteContact: true}),
		diago.WithMediaConfig(diago.MediaConfig{Codecs: []media.Codec{media.CodecAudioAlaw, media.CodecAudioUlaw}}),
		diago.WithServerRequestMiddleware(dialogPeers.middleware),
	)
	wastore.DeviceProps.Os = proto.String("WhatsSIP")
	refreshWhatsAppVersion(ctx)
	restartRequests := make(chan struct{}, 1)
	restart := func() {
		select {
		case restartRequests <- struct{}{}:
		default:
		}
	}
	accounts := &whatsappAccounts{}
	callSlot := make(chan struct{}, 1)
	newAccount := func(device *wastore.Device) *pairing {
		client := whatsmeow.NewClient(device, nil)
		accountCtx, stop := context.WithCancel(ctx)
		pair := &pairing{id: rand.Text(), client: client, root: accountCtx, stop: stop, paired: device.ID != nil, restart: restart}
		pair.reset = func() {
			stop()
			accounts.replace(pair)
		}
		var identityMu sync.Mutex
		var identity types.JID
		if device.ID != nil {
			identity = *device.ID
			pair.name = "+" + identity.User
			pair.identity = identity.ToNonAD().String()
		}
		pair.forgetLocal = func(ctx context.Context) error {
			identityMu.Lock()
			id := identity
			identityMu.Unlock()
			if id.IsEmpty() {
				return nil
			}
			saved, err := store.GetDevice(ctx, id)
			if err != nil || saved == nil {
				return err
			}
			return saved.Delete(ctx)
		}
		client.PrePairCallback = func(jid types.JID, _, _ string) bool {
			return accounts.reserveWhatsAppIdentity(pair, jid)
		}
		client.AddEventHandler(func(event any) {
			switch event := event.(type) {
			case *events.PairSuccess:
				identityMu.Lock()
				identity = event.ID
				identityMu.Unlock()
				pair.mu.Lock()
				pair.name = "+" + event.ID.User
				pair.identity = event.ID.ToNonAD().String()
				pair.pendingIdentity = ""
				pair.mu.Unlock()
			case *events.StreamReplaced:
				pair.mu.Lock()
				pair.status = "Another connection is using this WhatsApp link. Use Fix to pair this installation again."
				pair.mu.Unlock()
			case *events.LoggedOut:
				identityMu.Lock()
				id := identity
				identityMu.Unlock()
				pair.phoneUnpaired(func(ctx context.Context) bool {
					if id.IsEmpty() {
						return false
					}
					saved, err := store.GetDevice(ctx, id)
					return err == nil && saved == nil
				})
			}
		})
		(&bridge{phone: phone, dialogs: dialogPeers, route: func() *registrar {
			target, _ := passwords.accountRoute(pair.sipIdentity(), registry)
			return target
		}, allow: callers, silence: func(_ caller) bool {
			account, at := pair.sipIdentity(), time.Now()
			reason := passwords.snapshot().silenceReason(account, at)
			if reason == "" {
				return false
			}
			log.Print("SIP forwarding silenced: ", reason)
			historyCtx, cancel := context.WithTimeout(accountCtx, time.Second)
			defer cancel()
			if err := passwords.noteDND(historyCtx, account, at, reason); err != nil {
				log.Print("Could not save Do Not Disturb call history")
			}
			return true
		}, allowAll: func() bool { return passwords.snapshot().AllowAllCalls }, wa: client}).install(accountCtx, callSlot)
		return pair
	}
	accounts.create = func() *pairing {
		return newAccount(store.NewDevice())
	}
	for _, device := range devices {
		accounts.entries = append(accounts.entries, newAccount(device))
	}
	if len(accounts.entries) == 0 {
		accounts.entries = append(accounts.entries, accounts.create())
	}
	defer func() {
		for _, account := range accounts.list() {
			account.client.Disconnect()
		}
	}()
	admin := &http.Server{Addr: net.JoinHostPort(webAddress.String(), adminPort), TLSConfig: adminTLS, Handler: accounts.entries[0].dashboardHandler(passwords, callers, registry, accounts, connection), ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 45 * time.Second, WriteTimeout: 60 * time.Second, MaxHeaderBytes: 8192, ErrorLog: log.New(io.Discard, "", 0)}
	if err := applyManagedFirewall(ctx, firewallSettings{Bind: bind, Peer: peer, Peers: approvedPeers, Ports: ports, Protocol: protocol, AdminMode: connection.mode}); err != nil {
		return err
	}
	if err := phone.ServeBackground(ctx, func(d *diago.DialogServerSession) { _ = d.Respond(403, "Forbidden", nil) }); err != nil {
		return &sipListenerError{address: net.JoinHostPort(bind.String(), strconv.Itoa(sipPort)), protocol: protocol, cause: err}
	}
	if saveLocalSIPPort || saveLocalWebPort {
		if err := passwords.saveInitialPorts(ctx, ports); err != nil {
			return err
		}
		if saveLocalSIPPort {
			log.Printf("Default SIP port 5060 is in use. WhatsSIP will use %d.", sipPort)
		}
		if saveLocalWebPort {
			log.Printf("Default Dashboard port 8443 is in use. WhatsSIP will use %d.", webPort)
		}
	}
	if runtimeFile := os.Getenv("WHATSSIP_RUNTIME_FILE"); runtimeFile != "" {
		status := struct {
			PID             int          `json:"pid"`
			Bind            string       `json:"bind"`
			Peer            string       `json:"peer"`
			AdditionalPeers []netip.Addr `json:"additionalPeers,omitempty"`
			WebPort         int          `json:"webPort"`
			SIPPort         int          `json:"sipPort"`
			SIPProtocol     string       `json:"sipProtocol"`
			AdminMode       string       `json:"adminMode"`
			AdminLAN        string       `json:"adminLan,omitempty"`
			AdminLANSubnet  string       `json:"adminLanSubnet,omitempty"`
		}{os.Getpid(), bind.String(), peer.String(), approvedPeers, ports.Web, ports.SIP, protocol, connection.mode, "", ""}
		if lanListener != nil {
			status.AdminLAN = lanAddress.String()
			status.AdminLANSubnet = lanSubnet.Masked().String()
		}
		if err := saveAdminFile(runtimeFile, status); err != nil {
			return fmt.Errorf("could not record service readiness: %w", err)
		}
		defer os.Remove(runtimeFile)
		if debianService {
			portFile := filepath.Join(filepath.Dir(runtimeFile), "dashboard-port")
			if err := saveJSONFile(portFile, webPort, 0644); err != nil {
				return fmt.Errorf("could not publish the local Dashboard port: %w", err)
			}
			defer os.Remove(portFile)
		}
	}
	errc := make(chan error, 2)
	if lanListener != nil {
		go func() { errc <- admin.Serve(lanListener) }()
		log.Printf("LAN Dashboard: https://%s", lanListener.Addr())
	}
	serveDashboard := func(listener net.Listener) {
		switch {
		case connection.mode == "both":
			errc <- admin.Serve(newDashboardListener(listener, adminTLS))
		case adminTLS == nil:
			errc <- admin.Serve(listener)
		default:
			errc <- admin.ServeTLS(listener, "", "")
		}
	}
	go serveDashboard(listener)
	if windowsLocalDashboard != nil {
		go serveDashboard(windowsLocalDashboard)
	}
	for _, account := range accounts.list() {
		account.reconnect()
	}
	go connection.updates.run(ctx)
	log.Print("WhatsSIP started")
	for {
		select {
		case <-ctx.Done():
			_ = admin.Close()
			return nil
		case <-networkChanges:
			currentBind, currentNetwork := windowsSIPNetwork(configuredBind, configuredPeer, sipPort)
			if currentBind != bind || currentNetwork != activeNetwork {
				log.Print("Windows network changed. Refreshing listeners and firewall rules.")
				_ = admin.Close()
				return errRestartRequested
			}
		case <-restartRequests:
			shutdown, stop := context.WithTimeout(context.Background(), 2*time.Second)
			if admin.Shutdown(shutdown) != nil {
				_ = admin.Close()
			}
			stop()
			cancel()
			return errRestartRequested
		case <-errc:
			_ = admin.Close()
			return errors.New("dashboard listener failed")
		}
	}
}
