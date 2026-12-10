package main

import (
	"os"
	"path/filepath"
	"syscall"
	"testing"
)

func TestCallGateCoordinatesWithUpdater(t *testing.T) {
	path := filepath.Join(t.TempDir(), "call.lock")
	if err := os.WriteFile(path, nil, 0644); err != nil {
		t.Fatal(err)
	}
	gate, err := newCallGate(path)
	if err != nil {
		t.Fatal(err)
	}
	defer gate.close()
	updater, err := os.Open(path)
	if err != nil {
		t.Fatal(err)
	}
	defer updater.Close()
	if !gate.acquire() {
		t.Fatal("call could not acquire free gate")
	}
	if gate.acquire() {
		t.Fatal("second call acquired slot")
	}
	if err := syscall.Flock(int(updater.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err == nil {
		t.Fatal("updater interrupted active call")
	}
	gate.release()
	if err := syscall.Flock(int(updater.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		t.Fatal("updater could not acquire idle gate", err)
	}
	if gate.acquire() {
		t.Fatal("new call accepted during package installation")
	}
	if err := syscall.Flock(int(updater.Fd()), syscall.LOCK_UN); err != nil {
		t.Fatal(err)
	}
	if !gate.acquire() {
		t.Fatal("call did not resume after installation lock released")
	}
	gate.release()
}
