package main

import (
	"sync"
	"testing"

	"github.com/polymorfa/hypermeow/types"
)

func TestDuplicateWhatsAppPairing(t *testing.T) {
	accountID := types.NewADJID("447700900101", 0, 1)
	otherDevice := types.NewADJID("447700900101", 0, 8)
	existing := &pairing{identity: accountID.ToNonAD().String(), paired: true}
	candidate := &pairing{active: true}
	accounts := whatsappAccounts{entries: []*pairing{existing, candidate}}
	if accounts.reserveWhatsAppIdentity(candidate, otherDevice) {
		t.Fatal("accepted the same number with a different companion device ID")
	}
	if !candidate.duplicatePair || candidate.status != duplicateWhatsAppAccount {
		t.Fatal("duplicate attempt did not get a useful message")
	}
	if existing.identity != accountID.ToNonAD().String() || !existing.paired {
		t.Fatal("the active account was changed")
	}
	if !accounts.reserveWhatsAppIdentity(candidate, types.NewADJID("447700900102", 0, 1)) {
		t.Fatal("rejected a different WhatsApp number")
	}
}

func TestConcurrentWhatsAppPairingReservesNumber(t *testing.T) {
	first := &pairing{active: true}
	second := &pairing{active: true}
	accounts := whatsappAccounts{entries: []*pairing{first, second}}
	var runners sync.WaitGroup
	results := make(chan bool, 2)
	for i, account := range accounts.entries {
		runners.Go(func() {
			results <- accounts.reserveWhatsAppIdentity(account, types.NewADJID("447700900101", 0, uint8(i+1)))
		})
	}
	runners.Wait()
	close(results)
	accepted := 0
	for ok := range results {
		if ok {
			accepted++
		}
	}
	if accepted != 1 {
		t.Fatalf("accepted %d pairings for the same number", accepted)
	}
}
