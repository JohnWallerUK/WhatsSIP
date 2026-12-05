//go:build linux || darwin

package main

import "syscall"

func restrictNewFiles() {
	syscall.Umask(0077)
}

func restartProcess(executable string, args, environment []string) error {
	return syscall.Exec(executable, args, environment)
}

func runPlatformService() (bool, error) {
	return false, nil
}
