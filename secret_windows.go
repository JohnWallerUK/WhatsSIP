package main

import (
	"encoding/base64"
	"errors"
	"strings"
	"unsafe"

	"golang.org/x/sys/windows"
)

const protectedSecretPrefix = "dpapi:v1:"

func decodeStoredSecret(data []byte) (string, error) {
	value := strings.TrimSpace(string(data))
	encoded, protected := strings.CutPrefix(value, protectedSecretPrefix)
	if !protected {
		return value, nil
	}
	ciphertext, err := base64.StdEncoding.DecodeString(encoded)
	if err != nil || len(ciphertext) == 0 || len(ciphertext) > 65536 {
		return "", errors.New("invalid Windows-protected secret")
	}
	in := windows.DataBlob{Size: uint32(len(ciphertext)), Data: &ciphertext[0]}
	var out windows.DataBlob
	if err := windows.CryptUnprotectData(&in, nil, nil, 0, nil, windows.CRYPTPROTECT_UI_FORBIDDEN, &out); err != nil {
		return "", errors.New("could not decrypt the Windows-protected secret")
	}
	defer windows.LocalFree(windows.Handle(uintptr(unsafe.Pointer(out.Data))))
	plaintext := unsafe.Slice(out.Data, out.Size)
	defer clear(plaintext)
	return string(plaintext), nil
}
