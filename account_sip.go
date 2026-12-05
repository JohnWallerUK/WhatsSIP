package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"maps"
	"time"

	"github.com/emiago/sipgo/sip"
)

type accountSIP struct {
	User        string
	SHA256      string
	MD5         string
	Fingerprint [32]byte
}

func (v accountSIP) valid() bool {
	sha, shaErr := hex.DecodeString(v.SHA256)
	md, mdErr := hex.DecodeString(v.MD5)
	return digits.MatchString(v.User) && shaErr == nil && len(sha) == 32 &&
		mdErr == nil && len(md) == 16 && v.Fingerprint != ([32]byte{})
}

func (v accountSIP) registrar(shared *registrar) *registrar {
	return &registrar{peer: shared.peer, protocol: shared.protocol, user: v.User, sip256: v.SHA256, sipMD5: v.MD5}
}

func (p *adminPasswords) initializeRoutes(shared *registrar) {
	p.routes = make(map[string]*registrar, len(p.values.AccountSIP))
	for account, saved := range p.values.AccountSIP {
		p.routes[account] = saved.registrar(shared)
	}
}

func (p *adminPasswords) accountRoute(account string, shared *registrar) (*registrar, string) {
	p.mu.RLock()
	defer p.mu.RUnlock()
	if route := p.routes[account]; route != nil {
		return route, p.values.AccountSIP[account].User
	}
	return shared, ""
}

func (p *adminPasswords) register(shared *registrar, req *sip.Request, tx sip.ServerTransaction) {
	route := shared
	p.mu.RLock()
	if to := req.To(); to != nil {
		for account, saved := range p.values.AccountSIP {
			if to.Address.User == saved.User {
				route = p.routes[account]
				break
			}
		}
	}
	p.mu.RUnlock()
	route.register(req, tx)
}

func (p *adminPasswords) changeAccountSIP(ctx context.Context, shared *registrar, account, admin, username, password, confirmation string, useShared bool) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	if !p.values.matchesAdmin(admin) {
		return errors.New("The current admin password is incorrect.")
	}
	if account == "" {
		return errors.New("Pair this WhatsApp account before changing its SIP settings.")
	}
	next := p.values
	next.AccountSIP = maps.Clone(next.AccountSIP)
	if next.AccountSIP == nil {
		next.AccountSIP = make(map[string]accountSIP)
	}
	if useShared {
		delete(next.AccountSIP, account)
	} else {
		if !digits.MatchString(username) {
			return errors.New("Enter a SIP username containing 1 to 20 digits.")
		}
		if password != confirmation {
			return errors.New("The SIP passwords do not match.")
		}
		if !validNewPassword(password) {
			return errors.New("Use a SIP password of 24 to 128 characters without leading or trailing spaces.")
		}
		fingerprint := sha256.Sum256([]byte(password))
		if username == next.SIPUser {
			return errors.New("This username is already used by the shared SIP line.")
		}
		if password == admin || fingerprint == next.SIPFingerprint {
			return errors.New("Choose a password distinct from the admin and shared SIP passwords.")
		}
		for key, entry := range next.AccountSIP {
			if key != account && (username == entry.User || fingerprint == entry.Fingerprint) {
				return errors.New("Choose a username and password distinct from the other SIP accounts.")
			}
		}
		var credentials passwordValues
		credentials.setSIP(username, password)
		next.AccountSIP[account] = accountSIP{User: username, SHA256: credentials.SIP256, MD5: credentials.SIPMD5, Fingerprint: fingerprint}
	}
	ctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	if err := p.persist(ctx, next); err != nil {
		return errors.New("Could not save the SIP credentials.")
	}
	if useShared {
		delete(p.routes, account)
	} else {
		p.routes[account] = next.AccountSIP[account].registrar(shared)
	}
	p.values = next
	return nil
}
