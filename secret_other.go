//go:build !windows

package main

import "strings"

func decodeStoredSecret(data []byte) (string, error) {
	return strings.TrimSpace(string(data)), nil
}
