package main

import (
	"bytes"
	"context"
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"sync"
	"time"

	"go.mau.fi/whatsmeow/store/sqlstore"
	"golang.org/x/crypto/argon2"
)

const backupLimit = 64 << 20
const backupMagic = "WhatsSIP backup v1\n"

type backupManager struct {
	db       *sql.DB
	state    string
	config   string
	key      string
	user     string
	settings *adminPasswords
	mu       sync.Mutex
}

type backupLists struct {
	Allow []caller
	Block []caller
}

type backupPayload struct {
	Database []byte
	Key      string
	Lists    backupLists
}

func backupCipher(passphrase string, salt []byte) (cipher.AEAD, error) {
	if len(passphrase) < 16 || len(passphrase) > 256 {
		return nil, errors.New("Use a backup passphrase of 16 to 256 characters.")
	}
	key := argon2.IDKey([]byte(passphrase), salt, 3, 64*1024, 1, 32)
	defer clear(key)
	block, err := aes.NewCipher(key)
	if err != nil {
		return nil, err
	}
	return cipher.NewGCM(block)
}

func sealBackup(data backupPayload, passphrase string) ([]byte, error) {
	var salt [16]byte
	if _, err := rand.Read(salt[:]); err != nil {
		return nil, err
	}
	aead, err := backupCipher(passphrase, salt[:])
	if err != nil {
		return nil, err
	}
	plain, err := json.Marshal(data)
	if err != nil {
		return nil, err
	}
	defer clear(plain)
	if len(plain)+128 > backupLimit {
		return nil, errors.New("The backup is too large.")
	}
	nonce := make([]byte, aead.NonceSize())
	if _, err := rand.Read(nonce); err != nil {
		return nil, err
	}
	prefix := append([]byte(backupMagic), salt[:]...)
	prefix = append(prefix, nonce...)
	return aead.Seal(append([]byte(nil), prefix...), nonce, plain, prefix), nil
}

func unsealBackup(blob []byte, passphrase string) (backupPayload, error) {
	var data backupPayload
	const offset = len(backupMagic)
	if !bytes.HasPrefix(blob, []byte(backupMagic)) || len(blob) < offset+16+12+16 {
		return data, errors.New("Choose a WhatsSIP backup file.")
	}
	aead, err := backupCipher(passphrase, blob[offset:offset+16])
	if err != nil {
		return data, err
	}
	end := offset + 16 + aead.NonceSize()
	plain, err := aead.Open(nil, blob[offset+16:end], blob[end:], blob[:end])
	if err != nil {
		return data, errors.New("The backup passphrase is incorrect or the file is damaged.")
	}
	defer clear(plain)
	if err := json.Unmarshal(plain, &data); err != nil || len(data.Database) == 0 {
		return data, errors.New("The backup contents are invalid.")
	}
	if _, err := indexCallers(data.Lists.Allow); err != nil {
		return data, errors.New("The backup allow list is invalid.")
	}
	if _, err := indexCallers(data.Lists.Block); err != nil {
		return data, errors.New("The backup block list is invalid.")
	}
	return data, nil
}

// Export into a new encrypted database using SQLCipher's export function.
func exportSessionDB(ctx context.Context, db *sql.DB, path, key string) error {
	conn, err := db.Conn(ctx)
	if err != nil {
		return err
	}
	defer conn.Close()
	if _, err := conn.ExecContext(ctx, "ATTACH DATABASE ? AS backup KEY ?", path, "x'"+key+"'"); err != nil {
		return err
	}
	defer conn.ExecContext(context.Background(), "DETACH DATABASE backup")
	var version int
	if err := conn.QueryRowContext(ctx, "PRAGMA main.user_version").Scan(&version); err != nil {
		return err
	}
	if _, err := conn.ExecContext(ctx, "SELECT sqlcipher_export('backup')"); err != nil {
		return err
	}
	_, err = conn.ExecContext(ctx, fmt.Sprintf("PRAGMA backup.user_version = %d", version))
	return err
}

func (b *backupManager) download(ctx context.Context, lists backupLists, ports servicePorts, passphrase string) ([]byte, error) {
	dir, err := os.MkdirTemp(filepath.Dir(b.state), ".backup-")
	if err != nil {
		return nil, err
	}
	defer os.RemoveAll(dir)
	var raw [32]byte
	if _, err := rand.Read(raw[:]); err != nil {
		return nil, err
	}
	key := hex.EncodeToString(raw[:])
	path := filepath.Join(dir, "snapshot.db")
	if err := exportSessionDB(ctx, b.db, path, key); err != nil {
		return nil, err
	}
	snapshot, err := openSessionDB(path, key)
	if err != nil {
		return nil, err
	}
	settings, err := loadAdminPasswords(ctx, snapshot, "", b.user, "", "")
	if err == nil {
		values := settings.snapshot()
		values.Ports = ports
		err = settings.persist(ctx, values)
	}
	closeErr := snapshot.Close()
	if err != nil {
		return nil, err
	}
	if closeErr != nil {
		return nil, closeErr
	}
	file, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	data, err := io.ReadAll(io.LimitReader(file, backupLimit+1))
	if err != nil {
		return nil, err
	}
	if len(data) > backupLimit {
		return nil, errors.New("The backup is too large.")
	}
	return sealBackup(backupPayload{Database: data, Key: key, Lists: lists}, passphrase)
}

func (b *backupManager) prepareRestore(ctx context.Context, blob []byte, passphrase string, connection dashboardConnection) (servicePorts, error) {
	data, err := unsealBackup(blob, passphrase)
	if err != nil {
		return servicePorts{}, err
	}
	dir, err := os.MkdirTemp(filepath.Dir(b.state), ".restore-")
	if err != nil {
		return servicePorts{}, err
	}
	defer os.RemoveAll(dir)

	sourcePath := filepath.Join(dir, "source.db")
	if err := os.WriteFile(sourcePath, data.Database, 0600); err != nil {
		return servicePorts{}, err
	}
	source, err := openSessionDB(sourcePath, data.Key)
	if err != nil {
		return servicePorts{}, err
	}
	defer source.Close()
	var check string
	if err := source.QueryRowContext(ctx, "PRAGMA quick_check").Scan(&check); err != nil || check != "ok" {
		return servicePorts{}, errors.New("The stored database did not pass validation.")
	}
	var count int
	if err := source.QueryRowContext(ctx, "SELECT count(*) FROM whatssip_credentials WHERE id = 1").Scan(&count); err != nil || count != 1 {
		return servicePorts{}, errors.New("The backup has no WhatsSIP credentials.")
	}
	restored, err := loadAdminPasswords(ctx, source, "", b.user, "", "")
	if err != nil {
		return servicePorts{}, errors.New("The backup contains invalid sign-in or SIP settings.")
	}
	store := sqlstore.NewWithDB(source, "sqlite3", nil)
	if err := store.Upgrade(ctx); err != nil {
		return servicePorts{}, errors.New("The backup uses an incompatible WhatsApp session database.")
	}
	if _, err := store.GetAllDevices(ctx); err != nil {
		return servicePorts{}, errors.New("The saved WhatsApp sessions could not be read.")
	}
	probe, err := os.CreateTemp(b.config, ".restore-check-")
	if err != nil {
		return servicePorts{}, errors.New("The caller-list directory is not writable.")
	}
	_ = probe.Close()
	_ = os.Remove(probe.Name())
	values := restored.snapshot()
	if b.settings != nil {
		current := b.settings.snapshot().MFA
		if len(current.Secret) != 0 && bytes.Equal(current.Secret, values.MFA.Secret) {
			values.MFA.LastStep = max(values.MFA.LastStep, current.LastStep)
			unused := make(map[[32]byte]bool, len(current.Recovery))
			for _, hash := range current.Recovery {
				unused[hash] = true
			}
			var surviving [][32]byte
			for _, hash := range values.MFA.Recovery {
				if unused[hash] {
					surviving = append(surviving, hash)
				}
			}
			values.MFA.Recovery = surviving
		}
	}
	ports := values.Ports
	if ports != (servicePorts{}) {
		if err := ports.checkAvailable(connection.ports, connection.address, connection.sipProtocol); err != nil {
			return servicePorts{}, err
		}
	}

	staged := filepath.Join(dir, "staged.db")
	if err := exportSessionDB(ctx, source, staged, b.key); err != nil {
		return servicePorts{}, err
	}
	target, err := openSessionDB(staged, b.key)
	if err != nil {
		return servicePorts{}, err
	}
	lists, err := json.Marshal(data.Lists)
	if err == nil {
		err = (&adminPasswords{db: target}).persist(ctx, values)
	}
	if err == nil {
		_, err = target.ExecContext(ctx, "CREATE TABLE whatssip_restore_lists (value BLOB NOT NULL)")
	}
	if err == nil {
		_, err = target.ExecContext(ctx, "INSERT INTO whatssip_restore_lists VALUES (?)", lists)
	}
	closeErr := target.Close()
	if err != nil || closeErr != nil {
		return servicePorts{}, errors.New("Could not stage the backup.")
	}
	if err := os.Link(staged, b.state+".restore"); err != nil {
		return servicePorts{}, errors.New("Could not queue the restore. A restore may already be waiting.")
	}
	return ports, nil
}

func activateRestore(state, config string) error {
	pending := state + ".restore"
	if _, err := os.Stat(pending); os.IsNotExist(err) {
		return nil
	} else if err != nil {
		return err
	}
	for _, suffix := range []string{"-wal", "-shm", "-journal"} {
		if _, err := os.Stat(state + suffix); !os.IsNotExist(err) {
			return errors.New("The prior database still has a pending journal. Recover it before restoring.")
		}
	}
	previous := state + ".before-restore-" + time.Now().UTC().Format("20060102T150405.000000000")
	callerFiles := make(map[string][]byte, 2)
	for _, name := range []string{"allowlist.json", "blocklist.json"} {
		data, err := os.ReadFile(filepath.Join(config, name))
		if err != nil && !os.IsNotExist(err) {
			return err
		}
		callerFiles[name] = data
	}
	if err := saveAdminFile(previous+".callers.json", callerFiles); err != nil {
		return err
	}
	if err := os.Link(state, previous); err != nil {
		return err
	}
	return os.Rename(pending, state)
}

func restoreCallerFiles(ctx context.Context, db *sql.DB, config string) error {
	var exists int
	if err := db.QueryRowContext(ctx, "SELECT count(*) FROM sqlite_master WHERE type = 'table' AND name = 'whatssip_restore_lists'").Scan(&exists); err != nil || exists == 0 {
		return err
	}
	var blob []byte
	if err := db.QueryRowContext(ctx, "SELECT value FROM whatssip_restore_lists").Scan(&blob); err != nil {
		return err
	}
	var lists backupLists
	if err := json.Unmarshal(blob, &lists); err != nil {
		return err
	}
	if err := saveAdminFile(filepath.Join(config, "allowlist.json"), lists.Allow); err != nil {
		return err
	}
	if err := saveAdminFile(filepath.Join(config, "blocklist.json"), lists.Block); err != nil {
		return err
	}
	_, err := db.ExecContext(ctx, "DROP TABLE whatssip_restore_lists")
	return err
}

type restoreDataKey struct{}

func parseRestoreForm(r *http.Request) (*http.Request, error) {
	reader, err := r.MultipartReader()
	if err != nil {
		return r, err
	}
	fields := make(url.Values)
	var data []byte
	for {
		part, err := reader.NextPart()
		if err == io.EOF {
			break
		}
		if err != nil || len(fields) > 8 {
			return r, errors.New("invalid backup form")
		}
		name := part.FormName()
		if name == "backup" && part.FileName() != "" && data == nil {
			data, err = io.ReadAll(io.LimitReader(part, backupLimit+1))
			if err != nil || len(data) == 0 || len(data) > backupLimit {
				return r, errors.New("invalid backup file")
			}
		} else {
			value, err := io.ReadAll(io.LimitReader(part, 513))
			if err != nil || len(value) > 512 || fields.Has(name) {
				return r, errors.New("invalid backup form field")
			}
			fields.Set(name, string(value))
		}
	}
	if len(data) == 0 {
		return r, errors.New("missing backup file")
	}
	r.PostForm = fields
	return r.WithContext(context.WithValue(r.Context(), restoreDataKey{}, data)), nil
}
