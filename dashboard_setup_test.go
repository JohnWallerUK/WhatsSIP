package main

import (
	"net/http"
	"net/http/httptest"
	"net/netip"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
)

func TestDashboardFirstRunPassword(t *testing.T) {
	dir := t.TempDir()
	const code = "1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef"
	const password = "new independent dashboard password"
	codePath := filepath.Join(dir, "admin-setup-code")
	if err := os.WriteFile(codePath, []byte(code), 0600); err != nil {
		t.Fatal(err)
	}
	db, err := openSessionDB(filepath.Join(dir, "session.db"), strings.Repeat("a1", 32))
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	passwords, err := loadAdminPasswords(t.Context(), db, filepath.Join(dir, "credentials.json"), "6001", code, "distinct local SIP password")
	if err != nil {
		t.Fatal(err)
	}
	passwords.beginSetup(code, codePath)
	handler := (&pairing{}).dashboardHandler(passwords, nil, nil, nil, dashboardConnection{address: netip.MustParseAddr("192.168.0.10")})
	page := httptest.NewRecorder()
	handler.ServeHTTP(page, httptest.NewRequest(http.MethodGet, "/login", nil))
	token := regexp.MustCompile(`name="token" value="([^"]+)"`).FindStringSubmatch(page.Body.String())
	if len(token) != 2 || !strings.Contains(page.Body.String(), "Create the admin password") {
		t.Fatal("Dashboard did not expose initial setup")
	}
	submit := func(remote string, values url.Values, want int) {
		t.Helper()
		values.Set("token", token[1])
		request := httptest.NewRequest(http.MethodPost, "/login", strings.NewReader(values.Encode()))
		request.Header.Set("Content-Type", "application/x-www-form-urlencoded")
		request.RemoteAddr = remote
		recorder := httptest.NewRecorder()
		handler.ServeHTTP(recorder, request)
		if recorder.Code != want {
			t.Fatalf("status %d, want %d", recorder.Code, want)
		}
	}
	valid := url.Values{"setup-code": {code}, "replacement": {password}, "confirmation": {password}}
	submit("192.168.0.11:1234", valid, http.StatusForbidden)
	submit("192.168.0.10:1234", url.Values{"setup-code": {"invalid"}, "replacement": {password}, "confirmation": {password}}, http.StatusBadRequest)
	submit("192.168.0.10:1234", valid, http.StatusSeeOther)
	if passwords.setupPending() {
		t.Fatal("Dashboard remained in setup mode")
	}
	if _, err := os.Stat(codePath); !os.IsNotExist(err) {
		t.Fatal("used setup code was not removed")
	}
	submit("192.168.0.10:1234", url.Values{"password": {code}}, http.StatusUnauthorized)
	submit("192.168.0.10:1234", url.Values{"password": {password}}, http.StatusSeeOther)
}
