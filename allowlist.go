package main

import (
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"sync"
)

type caller struct {
	Important bool   `json:"important,omitempty"`
	LID       string `json:"lid"`
	Phone     string `json:"phone"`
	Username  string `json:"username"`
}

var callerName = regexp.MustCompile(`^[\p{L}\p{M}\p{N} ._'’‐-]{1,40}$`)
var phoneNumber = regexp.MustCompile(`^[1-9][0-9]{2,14}$`)

func loadAllowList(path string) (map[string]caller, error) {
	file, err := os.Open(path)
	if os.IsNotExist(err) {
		return map[string]caller{}, nil
	}
	if err != nil {
		return nil, err
	}
	defer file.Close()
	decoder := json.NewDecoder(io.LimitReader(file, 65537))
	decoder.DisallowUnknownFields()
	var configured []caller
	if err = decoder.Decode(&configured); err != nil {
		return nil, err
	}
	if decoder.Decode(new(any)) != io.EOF {
		return nil, errors.New("unexpected allow list content")
	}
	return indexCallers(configured)
}

func indexCallers(configured []caller) (map[string]caller, error) {
	entries := map[string]caller{}
	if len(configured) > 250 {
		return nil, errors.New("Each list supports up to 250 callers.")
	}
	for _, entry := range configured {
		if (entry.LID == "" && entry.Phone == "") || (entry.LID != "" && !digits.MatchString(entry.LID)) ||
			(entry.Phone != "" && (!strings.HasPrefix(entry.Phone, "+") || !phoneNumber.MatchString(entry.Phone[1:]))) {
			return nil, errors.New("Enter an international phone number or numeric WhatsApp LID.")
		}
		if entry.Username != "" && !callerName.MatchString(entry.Username) {
			return nil, errors.New("Use up to 40 characters for the caller name. Spaces, letters, numbers, apostrophes, hyphens, dots, and underscores are allowed.")
		}
		for _, id := range []string{entry.LID + "@lid", strings.TrimPrefix(entry.Phone, "+") + "@s.whatsapp.net"} {
			if strings.HasPrefix(id, "@") {
				continue
			}
			if _, exists := entries[id]; exists {
				return nil, errors.New("A caller with this number or LID already exists.")
			}
			entries[id] = entry
		}
	}
	return entries, nil
}

type allowedCallers struct {
	blocked *allowedCallers
	invalid bool
	mu      sync.RWMutex
	path    string
	entries map[string]caller
}

func (l *allowedCallers) invalidFile() bool {
	l.mu.RLock()
	defer l.mu.RUnlock()
	return l.invalid
}

func (l *allowedCallers) lookup(id string) (caller, bool) {
	l.mu.RLock()
	defer l.mu.RUnlock()
	entry, ok := l.entries[id]
	return entry, ok
}

func callerKey(entry caller) string {
	if entry.LID != "" {
		return entry.LID + "@lid"
	}
	return strings.TrimPrefix(entry.Phone, "+") + "@s.whatsapp.net"
}

func uniqueCallers(entries map[string]caller) []caller {
	result := make([]caller, 0, len(entries))
	for id, entry := range entries {
		if id == callerKey(entry) {
			result = append(result, entry)
		}
	}
	sort.Slice(result, func(i, j int) bool { return callerKey(result[i]) < callerKey(result[j]) })
	return result
}

func (l *allowedCallers) list() []caller {
	l.mu.RLock()
	defer l.mu.RUnlock()
	return uniqueCallers(l.entries)
}

func (l *allowedCallers) change(key string, replacement *caller) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	rows := uniqueCallers(l.entries)
	if key != "" {
		entry, ok := l.entries[key]
		if !ok || callerKey(entry) != key {
			return errors.New("Caller no longer exists. Reload the page.")
		}
		for i, row := range rows {
			if callerKey(row) == key {
				rows = append(rows[:i], rows[i+1:]...)
				break
			}
		}
	}
	if replacement != nil {
		rows = append(rows, *replacement)
	}
	index, err := indexCallers(rows)
	if err != nil {
		return err
	}
	if l.invalid {
		old, readErr := os.Open(l.path)
		if readErr != nil {
			return errors.New("Cannot preserve the old caller list. Check storage permissions.")
		}
		defer old.Close()
		backup, createErr := os.CreateTemp(filepath.Dir(l.path), filepath.Base(l.path)+"-invalid-*")
		if createErr != nil {
			return errors.New("Could not back up the old caller list.")
		}
		_, copyErr := io.Copy(backup, old)
		closeErr := backup.Close()
		if copyErr != nil || closeErr != nil {
			_ = os.Remove(backup.Name())
			return errors.New("Could not back up the old caller list.")
		}
	}
	if err = saveAdminFile(l.path, rows); err != nil {
		return errors.New("Could not save the caller list. Check storage permissions.")
	}
	l.entries = index
	l.invalid = false
	return nil
}
