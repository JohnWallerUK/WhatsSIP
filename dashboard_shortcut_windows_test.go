package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestWindowsDashboardShortcutPortChanges(t *testing.T) {
	dir := t.TempDir()
	for _, run := range []struct {
		port int
		mode string
		want string
	}{
		{8443, "http", "[InternetShortcut]\r\nURL=http://10.0.2.15:8443/\r\n"},
		{9443, "https", "[InternetShortcut]\r\nURL=https://10.0.2.15:9443/\r\n"},
	} {
		if err := writeDashboardShortcut(dir, "10.0.2.15", run.port, run.mode); err != nil {
			t.Fatal(err)
		}
		got, err := os.ReadFile(filepath.Join(dir, "WhatsSIP Dashboard.url"))
		if err != nil || string(got) != run.want {
			t.Fatalf("shortcut after changing to port %d: %q, %v", run.port, got, err)
		}
	}
	files, err := os.ReadDir(dir)
	if err != nil || len(files) != 1 {
		t.Fatalf("expected only the Dashboard shortcut: %v, %v", files, err)
	}
}
