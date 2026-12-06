package main

import (
	"context"
	"database/sql"
	"database/sql/driver"
	"encoding/hex"
	"errors"
	"net/url"
	"path/filepath"

	"github.com/mattn/go-sqlite3"
)

type sessionConnector struct {
	dsn    string
	sqlite *sqlite3.SQLiteDriver
}

func (c sessionConnector) Driver() driver.Driver { return c.sqlite }
func (c sessionConnector) Connect(ctx context.Context) (driver.Conn, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	return c.sqlite.Open(c.dsn)
}

func openSessionDB(path, key string) (*sql.DB, error) {
	secret, err := hex.DecodeString(key)
	if err != nil || len(secret) != 32 {
		return nil, errors.New("invalid session key")
	}
	// SQLCipher must apply the key as part of sqlite3_open_v2. The Go driver
	// runs its own connection pragmas before invoking ConnectHook.
	params := url.Values{"_foreign_keys": {"on"}, "_busy_timeout": {"5000"}, "_synchronous": {"FULL"}, "key": {"x'" + key + "'"}}
	pathURL := url.URL{Scheme: "file", Path: sqliteURIPath(filepath.ToSlash(path)), RawQuery: params.Encode()}
	conn := sessionConnector{dsn: pathURL.String(), sqlite: &sqlite3.SQLiteDriver{
		ConnectHook: func(c *sqlite3.SQLiteConn) error {
			rows, err := c.Query("PRAGMA cipher_version", nil)
			if err != nil {
				return errors.New("could not query SQLCipher version")
			}
			var version [1]driver.Value
			readErr := rows.Next(version[:])
			_ = rows.Close()
			if readErr != nil || version[0] == nil {
				return errors.New("SQLCipher unavailable")
			}
			if _, err := c.Exec("PRAGMA temp_store = MEMORY", nil); err != nil {
				return errors.New("could not set temporary storage policy")
			}
			return nil
		},
	}}
	return sql.OpenDB(conn), nil
}

// SQLite file URIs put a Windows drive letter in the path, after a slash.
func sqliteURIPath(path string) string {
	if len(path) >= 3 && path[1] == ':' && path[2] == '/' {
		return "/" + path
	}
	return path
}
