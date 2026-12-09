package main

import (
	"html"
	"path/filepath"
	"strings"
	"testing"

	"github.com/polymorfa/hypermeow/types"
)

func TestAccountCallerPolicyPrecedence(t *testing.T) {
	global := caller{Phone: "+447700900100", Important: true}
	local := caller{Phone: "+447700900101", LID: "12345", Important: true}
	unknown := caller{Phone: "+447700900102"}
	jid := func(c caller) types.JID {
		return types.NewJID(strings.TrimPrefix(c.Phone, "+"), types.DefaultUserServer)
	}
	alias := types.NewJID(local.LID, types.HiddenUserServer)
	for _, tc := range []struct {
		name, mode                string
		target                    types.JID
		alt                       types.JID
		globalAllow               bool
		globalBlock, accountBlock []caller
		want, important           bool
	}{
		{"inherit global allow", "inherit", jid(global), types.EmptyJID, false, nil, nil, true, true},
		{"inherit does not widen global allow list", "inherit", jid(local), types.EmptyJID, false, nil, nil, false, false},
		{"inherit local block overrides global allow", "inherit", jid(global), types.EmptyJID, false, nil, []caller{global}, false, false},
		{"account own allow replaces global", "allow-list", jid(local), types.EmptyJID, false, nil, nil, true, true},
		{"account only rejects global-only caller", "allow-list", jid(global), types.EmptyJID, true, nil, nil, false, false},
		{"account all admits unknown", "all", jid(unknown), types.EmptyJID, false, nil, nil, true, false},
		{"global block overrides account allow", "allow-list", jid(local), types.EmptyJID, true, []caller{local}, nil, false, false},
		{"global block alternate identity", "all", alias, jid(local), true, []caller{{Phone: local.Phone}}, nil, false, false},
		{"local block alternate identity", "all", jid(local), alias, true, nil, []caller{{LID: local.LID}}, false, false},
		{"unknown old mode fails closed", "invalid", jid(global), types.EmptyJID, true, nil, nil, false, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			g, _ := indexCallers([]caller{global})
			gb, _ := indexCallers(tc.globalBlock)
			b := bridge{allow: &allowedCallers{entries: g, blocked: &allowedCallers{entries: gb}}, accountPolicy: func() (accountCallerPolicy, bool) {
				return accountCallerPolicy{Mode: tc.mode, Allow: []caller{local}, Block: tc.accountBlock}, tc.globalAllow
			}}
			got, allowed := b.identify(t.Context(), tc.target, tc.alt)
			if allowed != tc.want || (allowed && got.Important != tc.important) {
				t.Fatalf("allowed %t important %t; want %t %t", allowed, got.Important, tc.want, tc.important)
			}
		})
	}
}
func TestAccountCallerRulesPersistAndStayIsolated(t *testing.T) {
	db, err := openSessionDB(filepath.Join(t.TempDir(), "state.db"), strings.Repeat("a1", 32))
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	p, err := loadAdminPasswords(t.Context(), db, "", "6001", strings.Repeat("a", 24), strings.Repeat("s", 24))
	if err != nil {
		t.Fatal(err)
	}
	a, b := "1111@s.whatsapp.net", "2222@s.whatsapp.net"
	if err = p.setAccountCallerMode(t.Context(), a, "allow-list"); err != nil {
		t.Fatal(err)
	}
	c := caller{Phone: "+447700900100", Important: true}
	if err = p.editAccountCaller(t.Context(), a, "allow", "", &c); err != nil {
		t.Fatal(err)
	}
	if err = p.editAccountCaller(t.Context(), a, "allow", "", &c); err == nil {
		t.Fatal("duplicate accepted")
	}
	if err = p.editAccountCaller(t.Context(), b, "block", "", &c); err != nil {
		t.Fatal(err)
	}
	restored, err := loadAdminPasswords(t.Context(), db, "", "6001", "", "")
	if err != nil {
		t.Fatal(err)
	}
	values := restored.snapshot().AccountCallerPolicies
	if values[a].effectiveMode() != "allow-list" || len(values[a].Allow) != 1 || len(values[a].Block) != 0 || values[b].effectiveMode() != "inherit" || len(values[b].Allow) != 0 || len(values[b].Block) != 1 || values[b].Block[0].Important {
		t.Fatal("account rules were not isolated or persisted")
	}
	if err = p.editAccountCaller(t.Context(), a, "allow", callerKey(c), nil); err != nil {
		t.Fatal(err)
	}
	if len(p.snapshot().AccountCallerPolicies[a].Allow) != 0 || len(p.snapshot().AccountCallerPolicies[b].Block) != 1 {
		t.Fatal("removal affected another account")
	}
}

func TestAccountCallerRuleForms(t *testing.T) {
	var buf strings.Builder
	view := dashboardView{FormToken: "form", Accounts: []accountStatus{
		{Number: 1, ID: "one", liveStatus: liveStatus{CanSetSIP: true, WhatsApp: "Connected"}, CallerPolicy: accountCallerPolicy{Mode: "allow-list", Allow: []caller{{Phone: "+447700900100", Important: true}}, Block: []caller{{Phone: "+447700900101"}}}},
		{Number: 2, ID: "two", liveStatus: liveStatus{CanSetSIP: true, WhatsApp: "Connected"}},
	}}
	if err := dashboardTemplate.Execute(&buf, view); err != nil {
		t.Fatal(err)
	}
	rendered := html.UnescapeString(buf.String())
	for _, needle := range []string{`id="account-rules-one"`, `id="account-rules-two"`, "The global block list always takes priority", `value="allow-list" checked`, `value="inherit" checked`, `action="/account-callers"`, "+447700900100", "+447700900101"} {
		if !strings.Contains(rendered, needle) {
			t.Fatalf("missing %q from account rule UI", needle)
		}
	}
}
