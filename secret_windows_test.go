package main

import (
	"encoding/base64"
	"strings"
	"testing"
	"unsafe"

	"golang.org/x/sys/windows"
)

func TestWindowsSecretProtection(t *testing.T) {
	plain := []byte("isolated test secret")
	in := windows.DataBlob{Size: uint32(len(plain)), Data: &plain[0]}
	var out windows.DataBlob
	if err := windows.CryptProtectData(&in, nil, nil, 0, nil, windows.CRYPTPROTECT_LOCAL_MACHINE|windows.CRYPTPROTECT_UI_FORBIDDEN, &out); err != nil {
		t.Fatal(err)
	}
	defer windows.LocalFree(windows.Handle(uintptr(unsafe.Pointer(out.Data))))
	stored := protectedSecretPrefix + base64.StdEncoding.EncodeToString(unsafe.Slice(out.Data, out.Size))
	if strings.Contains(stored, string(plain)) {
		t.Fatal("protected form includes plaintext")
	}
	got, err := decodeStoredSecret([]byte(stored))
	if err != nil || got != string(plain) {
		t.Fatalf("protected round trip failed: %v", err)
	}
	if _, err := decodeStoredSecret([]byte(protectedSecretPrefix + "invalid")); err == nil {
		t.Fatal("invalid protected secret was accepted")
	}
	if got, err := decodeStoredSecret(plain); err != nil || got != string(plain) {
		t.Fatal("legacy plaintext reading failed")
	}
}
