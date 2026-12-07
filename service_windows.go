package main

import (
	"context"
	"errors"
	"log"
	"os"
	"path/filepath"
	"strings"

	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/svc"
)

const windowsServiceName = "WhatsSIP"
const windowsServiceSIPBindFailure = 2
const windowsServiceWebBindFailure = 3

type windowsService struct{}

func (windowsService) Execute(_ []string, requests <-chan svc.ChangeRequest, statuses chan<- svc.Status) (bool, uint32) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	status := svc.Status{State: svc.StartPending}
	statuses <- status
	if err := configureWindowsDefaults(true); err != nil {
		log.Print(err)
		return true, 1
	}
	done := make(chan error, 1)
	go func() {
		for {
			err := run(ctx)
			if !errors.Is(err, errRestartRequested) || ctx.Err() != nil {
				done <- err
				return
			}
		}
	}()

	status = svc.Status{State: svc.Running, Accepts: svc.AcceptStop | svc.AcceptShutdown}
	statuses <- status
	for {
		select {
		case err := <-done:
			if err != nil && ctx.Err() == nil {
				log.Print(err)
				var listenerError *sipListenerError
				// sipgo describes UDP bind failures with a fixed prefix.
				if errors.As(err, &listenerError) && listenerError.protocol == "udp" &&
					strings.HasPrefix(listenerError.cause.Error(), "listen udp error") {
					return true, windowsServiceSIPBindFailure
				}
				var webError dashboardListenerError
				if errors.As(err, &webError) &&
					(errors.Is(err, windows.WSAEADDRINUSE) || errors.Is(err, windows.WSAEACCES)) {
					return true, windowsServiceWebBindFailure
				}
				return true, 1
			}
			return false, 0
		case request := <-requests:
			switch request.Cmd {
			case svc.Interrogate:
				statuses <- status
			case svc.Stop, svc.Shutdown:
				status = svc.Status{State: svc.StopPending}
				statuses <- status
				cancel()
			}
		}
	}
}

func configureWindowsDefaults(service bool) error {
	programData := os.Getenv("ProgramData")
	if programData == "" {
		return errors.New("Windows ProgramData directory is unavailable")
	}
	data := filepath.Join(programData, "WhatsSIP")
	if !service && os.Getenv("WHATSSIP_DATA_DIR") == "" {
		if _, err := os.Stat(data); os.IsNotExist(err) {
			legacy := filepath.Join(programData, "Waller.UK", "WhatsSIP Personal")
			if _, err := os.Stat(legacy); err == nil {
				data = legacy
			}
		}
	}
	if os.Getenv("WHATSSIP_SIP_PEER_IP") == "" && os.Getenv("WHATSSIP_FRITZ_IP") == "" {
		if err := os.Setenv("WHATSSIP_SIP_PEER_IP", "127.0.0.1"); err != nil {
			return err
		}
	}
	for name, value := range map[string]string{
		"WHATSSIP_DATA_DIR":   data,
		"WHATSSIP_BIND":       "127.0.0.1",
		"WHATSSIP_SIP_USER":   "6001",
		"WHATSSIP_SIP_MODE":   "udp-lab",
		"WHATSSIP_ADMIN_MODE": "http",
	} {
		if os.Getenv(name) == "" {
			if err := os.Setenv(name, value); err != nil {
				return err
			}
		}
	}
	if !service {
		return nil
	}
	data = os.Getenv("WHATSSIP_DATA_DIR")
	if err := os.Setenv("WHATSSIP_RUNTIME_FILE", filepath.Join(data, "runtime.json")); err != nil {
		return err
	}
	logFile, err := os.OpenFile(filepath.Join(data, "whatssip.log"), os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0600)
	if err != nil {
		return err
	}
	log.SetOutput(logFile)
	return nil
}

func runPlatformService() (bool, error) {

	if len(os.Args) == 3 && os.Args[1] == "--firewall-service" {
		return true, svc.Run(firewallServiceName, windowsFirewallService{program: os.Args[2]})
	}
	if len(os.Args) > 1 && os.Args[1] == "--service" {
		return true, svc.Run(windowsServiceName, windowsService{})
	}
	return false, configureWindowsDefaults(false)
}
