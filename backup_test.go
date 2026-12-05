package main

import (
	"net/netip"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"go.mau.fi/whatsmeow/store/sqlstore"
)

func TestEncryptedBackupAndRestore(t *testing.T) {
	t.Run("MFA disabled", func(t *testing.T) { testEncryptedBackupAndRestore(t, false) })
	t.Run("MFA enabled", func(t *testing.T) { testEncryptedBackupAndRestore(t, true) })
}

func testEncryptedBackupAndRestore(t *testing.T, mfaEnabled bool) {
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
	secret := []byte("fixture-mfa-secret!!")
	enableMFA := func() []string {
		t.Helper()
		codes, err := settings.configureMFA(ctx, settings.snapshot().sessionCredential(), admin, totp(secret, time.Now().Unix()/30), secret)
		if err != nil {
			t.Fatal(err)
		}
		return codes
	}
	var recoveryCodes []string
	if mfaEnabled {
		recoveryCodes = enableMFA()
	}
	if err := settings.setAllowAll(ctx, true); err != nil {
		t.Fatal(err)
	}
	if err := sqlstore.NewWithDB(db, "sqlite3", nil).Upgrade(ctx); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec("CREATE TABLE fixture (value TEXT); INSERT INTO fixture VALUES ('original')"); err != nil {
		t.Fatal(err)
	}
	passphrase := "Fixture backup passphrase"
	ports := servicePorts{Web: 8443, SIP: 15061}
	lists := backupLists{Allow: []caller{{Phone: "+447700900100", Username: "Allowed Fixture"}}, Block: []caller{{Phone: "+447700900101", Username: "Blocked Fixture"}}}
	manager := backupManager{db: db, state: state, config: root, key: key, user: "6001"}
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
	if mfaEnabled {
		if _, err := settings.configureMFA(ctx, settings.snapshot().sessionCredential(), admin, recoveryCodes[0], nil); err != nil {
			t.Fatal(err)
		}
	} else {
		enableMFA()
	}
	if _, err := db.Exec("UPDATE fixture SET value = 'changed'"); err != nil {
		t.Fatal(err)
	}
	connection := dashboardConnection{ports: ports, address: netip.MustParseAddr("127.0.0.1"), sipProtocol: "udp"}
	if got, err := manager.prepareRestore(ctx, blob, passphrase, connection); err != nil || got != ports {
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
	restored, err := loadAdminPasswords(ctx, db, "", "6001", "", "")
	if err != nil {
		t.Fatal(err)
	}
	_, signInErr := restored.authenticate(ctx, admin, "")
	if (signInErr != nil) != mfaEnabled {
		t.Fatalf("password-only sign-in after restore with MFA enabled=%t: %v", mfaEnabled, signInErr)
	}
	if mfaEnabled {
		if _, err := restored.authenticate(ctx, admin, recoveryCodes[0]); err != nil {
			t.Fatalf("restored recovery code: %v", err)
		}
		if _, err := restored.authenticate(ctx, admin, recoveryCodes[0]); err == nil {
			t.Fatal("restored recovery code could be reused")
		}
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
	previous, err := filepath.Glob(state + ".before-restore-*")
	if err != nil || len(previous) != 2 {
		t.Fatal("restore did not retain the old database and caller-list rollback copies")
	}
	if _, err := os.Stat(state + ".restore"); !os.IsNotExist(err) {
		t.Fatal("restore was left pending")
	}
}
