package main

import (
	"path/filepath"
	"strings"
	"testing"
)

func TestAccountNamesPersistence(t *testing.T) {
	db, err := openSessionDB(filepath.Join(t.TempDir(), "state.db"), strings.Repeat("a1", 32))
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	p, err := loadAdminPasswords(t.Context(), db, "", "6001", "admin password for account name test", "shared SIP password for account name test")
	if err != nil {
		t.Fatal(err)
	}
	a, b := "123456@s.whatsapp.net", "987654@s.whatsapp.net"
	if err := p.setAccountName(t.Context(), a, " John Waller "); err != nil {
		t.Fatal(err)
	}
	if err := p.setAccountName(t.Context(), b, "Granny"); err != nil {
		t.Fatal(err)
	}
	if err := p.setAccountName(t.Context(), a, strings.Repeat("a", 61)); err == nil {
		t.Fatal("overlong name accepted")
	}
	restored, err := loadAdminPasswords(t.Context(), db, "", "6001", "", "")
	if err != nil {
		t.Fatal(err)
	}
	if restored.snapshot().AccountNames[a] != "John Waller" || restored.snapshot().AccountNames[b] != "Granny" {
		t.Fatal("names not persisted or isolated")
	}
	if err := restored.setAccountName(t.Context(), a, ""); err != nil {
		t.Fatal(err)
	}
	if restored.snapshot().AccountNames[a] != "" || restored.snapshot().AccountNames[b] != "Granny" {
		t.Fatal("clearing name changed other account")
	}
}
