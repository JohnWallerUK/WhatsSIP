package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"regexp"
	"strconv"
	"time"
)

const latestReleaseURL = "https://api.github.com/repos/JohnWallerUK/WhatsSIP/releases/latest"

var releaseVersion = regexp.MustCompile(`^v?([0-9]+)\.([0-9]+)\.([0-9]+)(?:-[0-9]+)?$`)

func versionNumbers(version string) ([3]uint64, bool) {
	var numbers [3]uint64
	match := releaseVersion.FindStringSubmatch(version)
	if match == nil {
		return numbers, false
	}
	for i := range numbers {
		value, err := strconv.ParseUint(match[i+1], 10, 64)
		if err != nil {
			return numbers, false
		}
		numbers[i] = value
	}
	return numbers, true
}

func dashboardUpdateStatus(ctx context.Context, installed string) (string, error) {
	client := &http.Client{
		Timeout:       5 * time.Second,
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, latestReleaseURL, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("Accept", "application/vnd.github+json")
	resp, err := client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("GitHub returned HTTP %d", resp.StatusCode)
	}
	var release struct {
		Tag string `json:"tag_name"`
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&release); err != nil {
		return "", err
	}
	current, currentOK := versionNumbers(installed)
	latest, latestOK := versionNumbers(release.Tag)
	if !currentOK || !latestOK {
		return "", errors.New("unexpected WhatsSIP version format")
	}
	for i, number := range current {
		if latest[i] > number {
			return fmt.Sprintf("An update is available. Installed version %s. Latest release %s.", installed, release.Tag), nil
		}
		if latest[i] < number {
			return fmt.Sprintf("This build is newer than the latest public release %s.", release.Tag), nil
		}
	}
	return fmt.Sprintf("Installed version %s matches the latest application version. The latest installer release is %s.", installed, release.Tag), nil
}
