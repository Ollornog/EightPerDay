// SPDX-License-Identifier: MIT

// Package pgtest starts a throwaway PostgreSQL for tests: initdb into a temporary folder, a server that listens only on
// a Unix socket there, and a fresh database per call. It needs the server binaries (initdb, pg_ctl, postgres), found
// through $PG_BIN or under /usr/lib/postgresql/<version>/bin. Without them the test fails: a skipped database test is
// not a green one.
//
// The server must have the major version of the postgres image pinned in compose.yaml, the one production runs: a
// different major fails every database test (a test against 16 proves nothing about 19). scripts/check.sh starts that
// very image and hands its address over in $EIGHTPERDAY_TEST_PG_URL (an administrator URL, any database); then no
// local binaries are needed and a fresh database is created in it per call.
//
// Copied from UnderDoc (internal/db/pgtest, MIT, same author) rather than imported, so the library depends on nothing
// of the application that embeds it.
package pgtest

import (
	"context"
	"fmt"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
)

var (
	once    sync.Once
	cluster string // the folder with data and socket
	failure error
	count   atomic.Int64
	remote  string // $EIGHTPERDAY_TEST_PG_URL: a server that already runs (the image of compose.yaml), no local start
)

// wantedMajor reads the postgres major of compose.yaml (the first `image: postgres:<major>…` line), searching upward
// from the test's folder to the repository root.
func wantedMajor() (int, error) {
	dir, err := os.Getwd()
	if err != nil {
		return 0, err
	}
	pattern := regexp.MustCompile(`(?m)^\s*image:\s*postgres:(\d+)`)
	for {
		if text, err := os.ReadFile(filepath.Join(dir, "compose.yaml")); err == nil {
			m := pattern.FindSubmatch(text)
			if m == nil {
				return 0, fmt.Errorf("compose.yaml names no postgres image")
			}
			return strconv.Atoi(string(m[1]))
		}
		if parent := filepath.Dir(dir); parent != dir {
			dir = parent
			continue
		}
		return 0, fmt.Errorf("compose.yaml not found above the test folder")
	}
}

func binaries() (string, error) {
	if dir := os.Getenv("PG_BIN"); dir != "" {
		return dir, nil
	}
	found, _ := filepath.Glob("/usr/lib/postgresql/*/bin/initdb")
	if len(found) == 0 {
		return "", fmt.Errorf("no PostgreSQL server binaries: set PG_BIN or install them (the CI images have them)")
	}
	slices.Sort(found)
	return filepath.Dir(found[len(found)-1]), nil
}

func start() {
	if remote = os.Getenv("EIGHTPERDAY_TEST_PG_URL"); remote != "" {
		return
	}
	bin, err := binaries()
	if err != nil {
		failure = err
		return
	}
	// Not t.TempDir: the server outlives a single test. The folder goes when the test binary ends (Main below).
	cluster, err = os.MkdirTemp("", "eightperday-pg-")
	if err != nil {
		failure = err
		return
	}
	data := filepath.Join(cluster, "data")
	run := func(name string, args ...string) error {
		out, err := exec.Command(filepath.Join(bin, name), args...).CombinedOutput()
		if err != nil {
			return fmt.Errorf("%s: %v\n%s", name, err, out)
		}
		return nil
	}
	if failure = run("initdb", "-D", data, "-U", "eightperday", "-A", "trust", "--no-sync", "-E", "UTF8", "--locale=C"); failure != nil {
		return
	}
	options := fmt.Sprintf("-k %s -c listen_addresses='' -c fsync=off -c synchronous_commit=off -c full_page_writes=off", cluster)
	failure = run("pg_ctl", "-D", data, "-o", options, "-l", filepath.Join(cluster, "log"), "-w", "-t", "30", "start")
}

// Main runs the tests of a package and stops the server afterwards. Call it from TestMain.
func Main(m *testing.M) int {
	code := m.Run()
	if cluster != "" {
		if bin, err := binaries(); err == nil {
			_ = exec.Command(filepath.Join(bin, "pg_ctl"), "-D", filepath.Join(cluster, "data"), "-m", "immediate", "-w", "stop").Run()
		}
		_ = os.RemoveAll(cluster)
	}
	return code
}

// URL returns the address of a new, empty database, only for this test.
func URL(t *testing.T) string {
	t.Helper()
	once.Do(start)
	if failure != nil {
		t.Fatal(failure)
	}
	name := fmt.Sprintf("t%d_%d", os.Getpid(), count.Add(1))
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	admin, err := pgx.Connect(ctx, address("postgres"))
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = admin.Close(context.Background()) }()
	want, err := wantedMajor()
	if err != nil {
		t.Fatal(err)
	}
	var num int
	if err := admin.QueryRow(ctx, "SELECT current_setting('server_version_num')::int").Scan(&num); err != nil {
		t.Fatal(err)
	}
	if got := num / 10000; got != want {
		t.Fatalf("the test server is PostgreSQL %d, compose.yaml pins %d: the tests must run on the major production runs "+
			"(scripts/check.sh starts that image; or set EIGHTPERDAY_TEST_PG_URL)", got, want)
	}
	if _, err := admin.Exec(ctx, "CREATE DATABASE "+name); err != nil {
		t.Fatal(err)
	}
	return address(name)
}

func address(database string) string {
	if remote != "" {
		u, err := url.Parse(remote)
		if err != nil {
			failure = err
			return remote
		}
		u.Path = "/" + database
		return u.String()
	}
	return "postgres://eightperday@/" + database + "?host=" + strings.ReplaceAll(cluster, "/", "%2F")
}
