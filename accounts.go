package main

import (
	"sync"
)

type whatsappAccounts struct {
	mu      sync.RWMutex
	entries []*pairing
	create  func(int) *pairing
}

func (a *whatsappAccounts) list() []*pairing {
	a.mu.RLock()
	defer a.mu.RUnlock()
	return append([]*pairing(nil), a.entries...)
}

func (a *whatsappAccounts) find(id string) *pairing {
	a.mu.RLock()
	defer a.mu.RUnlock()
	for _, account := range a.entries {
		if account.id == id {
			return account
		}
	}
	return nil
}

func (a *whatsappAccounts) add() *pairing {
	a.mu.Lock()
	defer a.mu.Unlock()
	for _, account := range a.entries {
		if account.begin() {
			return account
		}
		account.mu.Lock()
		pairingInProgress := account.active && !account.paired && !account.revoked
		account.mu.Unlock()
		if pairingInProgress {
			return account
		}
	}
	account := a.create(len(a.entries) + 1)
	a.entries = append(a.entries, account)
	account.begin()
	return account
}

func (a *whatsappAccounts) replace(index int, previous *pairing) {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.entries[index-1] == previous {
		previous.client.Disconnect()
		a.entries[index-1] = a.create(index)
	}
}
