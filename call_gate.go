package main

import (
	"errors"
	"os"
	"syscall"
)

// The in-process slot permits one bridge call. Debian additionally shares an
// advisory lock with the privileged updater, so an active/ringing call cannot
// race a verified package installation.
type callGate struct {
	slot chan struct{}
	lock *os.File
}

func newCallGate(path string) (*callGate, error) {
	gate := &callGate{slot: make(chan struct{}, 1)}
	if path == "" {
		return gate, nil
	}
	file, err := os.OpenFile(path, os.O_RDONLY|syscall.O_NOFOLLOW|syscall.O_NONBLOCK, 0)
	if err != nil {
		return nil, errors.New("could not open the call/update coordination lock")
	}
	info, err := file.Stat()
	if err != nil || !info.Mode().IsRegular() {
		file.Close()
		return nil, errors.New("invalid call/update coordination lock")
	}
	gate.lock = file
	return gate, nil
}

func (g *callGate) acquire() bool {
	select {
	case g.slot <- struct{}{}:
	default:
		return false
	}
	if g.lock != nil && syscall.Flock(int(g.lock.Fd()), syscall.LOCK_EX|syscall.LOCK_NB) != nil {
		<-g.slot
		return false
	}
	return true
}

func (g *callGate) release() {
	if g.lock != nil {
		_ = syscall.Flock(int(g.lock.Fd()), syscall.LOCK_UN)
	}
	<-g.slot
}

func (g *callGate) close() {
	if g.lock != nil {
		_ = g.lock.Close()
	}
}
