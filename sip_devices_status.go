package main

import (
	"net/netip"
	"sort"
)

type sipExtensionStatus struct {
	User  string
	State string
}
type sipDeviceStatus struct {
	IP         string
	Primary    bool
	Extensions []sipExtensionStatus
	State      string
}

func (p *adminPasswords) sipDeviceStatuses(shared *registrar) []sipDeviceStatus {
	if shared == nil {
		return nil
	}
	addresses := append([]netip.Addr{shared.peer}, shared.approvedPeers...)
	rows := make([]sipDeviceStatus, 0, len(addresses))
	index := make(map[netip.Addr]int, len(addresses))
	for i, addr := range addresses {
		if !addr.IsValid() {
			continue
		}
		if _, exists := index[addr]; exists {
			continue
		}
		index[addr] = len(rows)
		rows = append(rows, sipDeviceStatus{IP: addr.String(), Primary: i == 0, State: "No SIP extension assigned", Extensions: []sipExtensionStatus{}})
	}
	p.mu.RLock()
	routes := make([]*registrar, 0, len(p.routes)+1)
	routes = append(routes, shared)
	for _, route := range p.routes {
		if route != nil && route != shared {
			routes = append(routes, route)
		}
	}
	p.mu.RUnlock()
	for _, route := range routes {
		i, exists := index[route.peer]
		if !exists {
			continue
		}
		target, active := route.target()
		if target.User == "" {
			continue
		}
		state := "Waiting for registration"
		if active {
			state = "Registered"
			rows[i].State = "Registered"
		} else if rows[i].State != "Registered" {
			rows[i].State = state
		}
		rows[i].Extensions = append(rows[i].Extensions, sipExtensionStatus{User: target.User, State: state})
	}
	for i := range rows {
		sort.Slice(rows[i].Extensions, func(a, b int) bool { return rows[i].Extensions[a].User < rows[i].Extensions[b].User })
	}
	return rows
}
