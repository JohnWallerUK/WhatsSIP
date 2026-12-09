package main

import (
	"bytes"
	"io"
	"net/http"
	"strings"
	"testing"
)

type updateTestTransport func(*http.Request) (*http.Response, error)

func (t updateTestTransport) RoundTrip(r *http.Request) (*http.Response, error) {
	return t(r)
}

func TestDashboardInstallButtonAfterNewerRelease(t *testing.T) {
	original := http.DefaultTransport
	t.Cleanup(func() { http.DefaultTransport = original })
	http.DefaultTransport = updateTestTransport(func(r *http.Request) (*http.Response, error) {
		if r.URL.String() != latestReleaseURL {
			t.Fatalf("unexpected update URL %s", r.URL)
		}
		return &http.Response{
			StatusCode: http.StatusOK,
			Body:       io.NopCloser(strings.NewReader(`{"tag_name":"v0.2.0-1"}`)),
		}, nil
	})

	for _, tc := range []struct {
		installed string
		available string
	}{
		{"0.1.34-1", "v0.2.0-1"},
		{"0.2.0-1", ""},
		{"0.2.1-1", ""},
	} {
		t.Run(tc.installed, func(t *testing.T) {
			message, tag, err := dashboardUpdateStatus(t.Context(), tc.installed)
			if err != nil || tag != tc.available {
				t.Fatalf("update tag %q, want %q, error %v", tag, tc.available, err)
			}
			if tag != "" && (!strings.Contains(message, "Ring ring!") || !strings.Contains(message, tc.installed) || !strings.Contains(message, tag)) {
				t.Fatalf("update notice must include its version details: %s", message)
			}
			var html bytes.Buffer
			view := dashboardView{CanBackup: true, CanScheduleUpdates: true, UpdatesOpen: true, AvailableUpdate: tag, Message: message}
			if err := dashboardTemplate.Execute(&html, view); err != nil {
				t.Fatal(err)
			}
			_, form, found := strings.Cut(html.String(), `action="/updates/install"`)
			if strings.Contains(html.String(), "Upgrade now") != (tag != "") {
				t.Fatal("unexpected inline upgrade action")
			}
			if found != (tag != "") {
				t.Fatal("unexpected install update button")
			}
			if found {
				form, _, _ = strings.Cut(form, "</form>")
				if !strings.Contains(form, `name="token"`) || strings.Contains(form, `type="password"`) {
					t.Fatal("install update requires the form token without a password prompt")
				}
			}
		})
	}
}
