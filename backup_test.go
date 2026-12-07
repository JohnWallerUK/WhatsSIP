package main

import (
	"bytes"
	"context"
	"database/sql"
	"errors"
	"net"
	"net/netip"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"go.mau.fi/whatsmeow/proto/waAdv"
	"go.mau.fi/whatsmeow/store/sqlstore"
	"go.mau.fi/whatsmeow/types"
)

func TestEncryptedBackupAndRestore(t *testing.T) {
	ctx := t.Context()
	root := t.TempDir()
	key := strings.Repeat("12", 32)
	state := filepath.Join(root, "session.db")
	db, err := openSessionDB(state, key)
	if err != nil {
		t.Fatal(err)
	}
	db.SetMaxOpenConns(1)
	defer db.Close()
	admin := strings.Repeat("a", 24)
	settings, err := loadAdminPasswords(ctx, db, "", "6001", admin, strings.Repeat("s", 24))
	if err != nil {
		t.Fatal(err)
	}
	if err := settings.setAllowAll(ctx, true); err != nil {
		t.Fatal(err)
	}
	account := "123456@s.whatsapp.net"
	schedule := dndSchedule{Zone: "Europe/London", Manual: true, Weekly: "Mon 22:00 07:00",
		Calendar: "ring 2026-12-08T04:00 2026-12-08T05:00", Until: time.Date(2026, 12, 9, 20, 0, 0, 0, time.UTC)}
	if err := settings.saveDND(ctx, account, schedule); err != nil {
		t.Fatal(err)
	}
	if err := settings.noteDND(ctx, account, schedule.Until, "Manual Do Not Disturb"); err != nil {
		t.Fatal(err)
	}
	if err := sqlstore.NewWithDB(db, "sqlite3", nil).Upgrade(ctx); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec("CREATE TABLE fixture (value TEXT); INSERT INTO fixture VALUES ('original')"); err != nil {
		t.Fatal(err)
	}
	addFixtureWhatsAppDevice(t, ctx, db)
	passphrase := "Fixture backup passphrase"
	ports := servicePorts{Web: 8443, SIP: 15061}
	lists := backupLists{Allow: []caller{{Phone: "+447700900100", Username: "Allowed Fixture", Important: true}}, Block: []caller{{Phone: "+447700900101", Username: "Blocked Fixture"}}}
	activeDevices := &sipDevices{Bind: "127.0.0.1", Default: "127.0.0.1"}
	manager := backupManager{db: db, state: state, config: root, key: key, user: "6001", activeDevices: activeDevices}
	blob, err := manager.download(ctx, lists, ports, passphrase)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(blob), "Blocked Fixture") || strings.Contains(string(blob), key) {
		t.Fatal("secret data appeared outside the encrypted envelope")
	}
	if _, err := unsealBackup(blob, "Wrong fixture passphrase"); err == nil {
		t.Fatal("backup opened with the wrong passphrase")
	}
	blob[len(blob)-1] ^= 1
	if _, err := unsealBackup(blob, passphrase); err == nil {
		t.Fatal("backup opened after tampering")
	}
	blob[len(blob)-1] ^= 1
	if _, err := db.Exec("UPDATE fixture SET value = 'changed'"); err != nil {
		t.Fatal(err)
	}
	connection := dashboardConnection{ports: ports, address: netip.MustParseAddr("127.0.0.1"), sipProtocol: "udp"}
	if got, _, err := manager.prepareRestore(ctx, blob, passphrase, connection, "", true, false); err != nil || got != ports {
		t.Fatalf("stage restore: %v, %v", got, err)
	}
	var marker string
	if err := db.QueryRow("SELECT value FROM fixture").Scan(&marker); err != nil || marker != "changed" {
		t.Fatal("staging changed the live database")
	}
	if err := db.Close(); err != nil {
		t.Fatal(err)
	}
	if err := activateRestore(state, root); err != nil {
		t.Fatal(err)
	}
	db, err = openSessionDB(state, key)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	restoredCredentials, err := loadAdminPasswords(ctx, db, "", "6001", "", "")
	if err != nil {
		t.Fatal(err)
	}
	if restoredDevices := restoredCredentials.snapshot().SIPDevices; restoredDevices == nil || *restoredDevices != *activeDevices {
		t.Fatalf("restored SIP settings: got %+v, want %+v", restoredDevices, activeDevices)
	}
	saved, err := sqlstore.NewWithDB(db, "sqlite3", nil).GetAllDevices(ctx)
	if err != nil || len(saved) != 1 {
		t.Fatalf("same-install restore did not retain its linked device: %v, %v", len(saved), err)
	}
	if err := restoreCallerFiles(ctx, db, root); err != nil {
		t.Fatal(err)
	}
	if err := db.QueryRow("SELECT value FROM fixture").Scan(&marker); err != nil || marker != "original" {
		t.Fatal("restored database did not contain the original value")
	}
	entries, err := loadAllowList(filepath.Join(root, "blocklist.json"))
	if err != nil || entries["447700900101@s.whatsapp.net"].Username != "Blocked Fixture" {
		t.Fatal("block list was not restored")
	}
	allowed, err := loadAllowList(filepath.Join(root, "allowlist.json"))
	if err != nil || !allowed["447700900100@s.whatsapp.net"].Important {
		t.Fatal("important caller flag was not restored")
	}
	restored, err := loadAdminPasswords(ctx, db, "", "6001", "", "")
	if err != nil {
		t.Fatal(err)
	}
	restoredValues := restored.snapshot()
	if got := restoredValues.DND[account]; got != schedule {
		t.Fatalf("Do Not Disturb settings were not restored: %+v", got)
	}
	if history := restoredValues.DNDHistory[account]; len(history) != 1 || history[0].Reason != "Manual Do Not Disturb" {
		t.Fatalf("Do Not Disturb history was not restored: %+v", history)
	}
	previous, err := filepath.Glob(state + ".before-restore-*")
	if err != nil || len(previous) != 2 {
		t.Fatal("restore did not retain the old database and caller-list rollback copies")
	}
	if _, err := os.Stat(state + ".restore"); !os.IsNotExist(err) {
		t.Fatal("restore was left pending")
	}
}

func TestBackupRestoresAdminOnAnotherInstallation(t *testing.T) {
	for _, tc := range []struct {
		name string
		mfa  bool
	}{{"MFA disabled", false}, {"MFA enabled", true}} {
		t.Run(tc.name, func(t *testing.T) {
			ctx := t.Context()
			const admin = "source administrator password"
			const passphrase = "portable backup passphrase"
			ports := servicePorts{Web: 8443, SIP: 15061}
			source := t.TempDir()
			sourcePath := filepath.Join(source, "session.db")
			sourceKey := strings.Repeat("12", 32)
			db, err := openSessionDB(sourcePath, sourceKey)
			if err != nil {
				t.Fatal(err)
			}
			defer db.Close()
			settings, err := loadAdminPasswords(ctx, db, "", "6001", admin, "source SIP fixture password")
			if err != nil {
				t.Fatal(err)
			}
			var authenticator []byte
			var recovery string
			if tc.mfa {
				authenticator = bytes.Repeat([]byte{0x2a}, 20)
				code := totp(authenticator, time.Now().Unix()/30)
				codes, err := settings.configureMFA(ctx, settings.snapshot().sessionCredential(), admin, code, authenticator)
				if err != nil {
					t.Fatal(err)
				}
				recovery = codes[0]
			}
			if err := sqlstore.NewWithDB(db, "sqlite3", nil).Upgrade(ctx); err != nil {
				t.Fatal(err)
			}
			addFixtureWhatsAppDevice(t, ctx, db)
			exporter := backupManager{db: db, state: sourcePath, key: sourceKey, user: "6001"}
			blob, err := exporter.download(ctx, backupLists{}, ports, passphrase)
			if err != nil {
				t.Fatal(err)
			}

			target := t.TempDir()
			targetPath := filepath.Join(target, "session.db")
			targetKey := strings.Repeat("34", 32)
			targetDB, err := openSessionDB(targetPath, targetKey)
			if err != nil {
				t.Fatal(err)
			}
			targetSettings, err := loadAdminPasswords(ctx, targetDB, "", "6001", "destination fixture password", "destination SIP fixture password")
			if err != nil {
				targetDB.Close()
				t.Fatal(err)
			}
			importer := backupManager{db: targetDB, state: targetPath, config: target, key: targetKey, user: "6001", settings: targetSettings}
			connection := dashboardConnection{ports: ports, address: netip.MustParseAddr("127.0.0.1"), sipProtocol: "udp"}
			_, _, err = importer.prepareRestore(ctx, blob, passphrase, connection, "", true, false)
			targetDB.Close()
			if err != nil {
				t.Fatal(err)
			}
			if err := activateRestore(targetPath, target); err != nil {
				t.Fatal(err)
			}
			restoredDB, err := openSessionDB(targetPath, targetKey)
			if err != nil {
				t.Fatal(err)
			}
			defer restoredDB.Close()
			restored, err := loadAdminPasswords(ctx, restoredDB, "", "6001", "", "")
			if err != nil {
				t.Fatal(err)
			}
			values := restored.snapshot()
			if !values.matchesAdmin(admin) || !bytes.Equal(values.MFA.Secret, authenticator) {
				t.Fatal("the original login and MFA configuration did not survive migration")
			}
			if tc.mfa {
				if _, valid := values.MFA.consume(recovery, time.Now()); !valid {
					t.Fatal("the original recovery code did not survive migration")
				}
			}
			devices, err := sqlstore.NewWithDB(restoredDB, "sqlite3", nil).GetAllDevices(ctx)
			if err != nil || len(devices) != 0 {
				t.Fatalf("migration must require a fresh linked-device pairing: %d, %v", len(devices), err)
			}
		})
	}
}

func addFixtureWhatsAppDevice(t *testing.T, ctx context.Context, db *sql.DB) {
	t.Helper()
	device := sqlstore.NewWithDB(db, "sqlite3", nil).NewDevice()
	id := types.NewADJID("447700900199", 0, 1)
	device.ID = &id
	device.Account = &waAdv.ADVSignedDeviceIdentity{
		Details:             []byte("fixture"),
		AccountSignature:    make([]byte, 64),
		AccountSignatureKey: make([]byte, 32),
		DeviceSignature:     make([]byte, 64),
	}
	if err := device.Save(ctx); err != nil {
		t.Fatal(err)
	}
}

func TestRestoreCanUseFreePorts(t *testing.T) {
	web, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer web.Close()
	sip, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer sip.Close()
	occupied := servicePorts{Web: web.Addr().(*net.TCPAddr).Port, SIP: sip.LocalAddr().(*net.UDPAddr).Port}
	if occupied.Web == occupied.SIP {
		t.Skip("TCP and UDP received the same ephemeral port")
	}
	address := netip.MustParseAddr("127.0.0.1")
	connection := dashboardConnection{address: address, sipProtocol: "udp"}
	if _, err := connection.restorePorts(occupied, address, false); !errors.Is(err, errWebPortBusy) {
		t.Fatalf("restore without permission returned %v", err)
	}
	selected, err := connection.restorePorts(occupied, address, true)
	if err != nil {
		t.Fatal(err)
	}
	if selected.Web < 18443 || selected.Web > 18482 || selected.SIP < 15061 || selected.SIP > 15100 {
		t.Fatalf("unexpected replacement ports: %+v", selected)
	}
	if err := connection.checkPorts(selected, address); err != nil {
		t.Fatalf("replacement ports are unavailable: %v", err)
	}
}
