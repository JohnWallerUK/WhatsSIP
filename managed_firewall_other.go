//go:build !windows

package main

import "context"

func managedFirewallEnabled() bool                                 { return false }
func checkManagedFirewall(context.Context) error                   { return nil }
func applyManagedFirewall(context.Context, firewallSettings) error { return nil }
