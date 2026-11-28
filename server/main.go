package main

import (
	"bytes"
	"compress/gzip"
	"context"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/signal"
	"strings"
	"sync"
	"time"
)

const protocol = 2

func token() string            { return rand.Text() + rand.Text() }
func digest(s string) [32]byte { return sha256.Sum256([]byte(s)) }
func equal(a, b string) bool {
	x, y := digest(a), digest(b)
	return subtle.ConstantTimeCompare(x[:], y[:]) == 1
}
func reply(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}
func problem(w http.ResponseWriter, status int, message string) {
	reply(w, status, map[string]string{"error": message})
}
func body(w http.ResponseWriter, r *http.Request, v any) bool { return bodyLimit(w, r, v, 16384) }
func bodyLimit(w http.ResponseWriter, r *http.Request, v any, limit int64) bool {
	r.Body = http.MaxBytesReader(w, r.Body, limit)
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()
	if err := dec.Decode(v); err != nil {
		problem(w, 400, "invalid JSON request")
		return false
	}
	var extra any
	if dec.Decode(&extra) != io.EOF {
		problem(w, 400, "one JSON object required")
		return false
	}
	return true
}
func bearer(r *http.Request) string {
	return strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
}
func loopbackHost(s string) bool {
	return strings.EqualFold(s, "localhost") || net.ParseIP(s) != nil && net.ParseIP(s).IsLoopback()
}
func trustedURL(raw string) bool {
	u, e := url.Parse(raw)
	return e == nil && u.User == nil && u.Host != "" && (u.Scheme == "https" || u.Scheme == "http" && loopbackHost(u.Hostname()))
}

type rateBucket struct {
	at   time.Time
	used int
}
type limiter struct {
	mu      sync.Mutex
	entries map[string]rateBucket
}

func (l *limiter) allow(key string, max int, window time.Duration) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.entries == nil {
		l.entries = make(map[string]rateBucket)
	}
	now := time.Now()
	b := l.entries[key]
	if now.Sub(b.at) >= window {
		b = rateBucket{at: now}
	}
	if b.used >= max {
		return false
	}
	if len(l.entries) >= 4096 {
		for k, v := range l.entries {
			if now.Sub(v.at) >= window {
				delete(l.entries, k)
			}
		}
		if len(l.entries) >= 4096 {
			return false
		}
	}
	b.used++
	l.entries[key] = b
	return true
}
func remoteIP(r *http.Request) string { h, _, _ := net.SplitHostPort(r.RemoteAddr); return h }

// Buffer ordinary JSON replies so socket writes never occur while holding
// the match/auth state mutex. SSE manages its own per-write deadlines.
type responseBuffer struct {
	header http.Header
	bytes.Buffer
	status int
}

func (b *responseBuffer) Header() http.Header { return b.header }
func (b *responseBuffer) WriteHeader(code int) {
	if b.status == 0 {
		b.status = code
	}
}
func (b *responseBuffer) Write(p []byte) (int, error) {
	if b.status == 0 {
		b.status = 200
	}
	return b.Buffer.Write(p)
}

type transferControllerKey struct{}

func bounded(h http.Handler) http.Handler {
	slots := make(chan struct{}, 128)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		_ = http.NewResponseController(w).SetWriteDeadline(time.Now().Add(5 * time.Second))
		select {
		case slots <- struct{}{}:
			defer func() { <-slots }()
		default:
			problem(w, 503, "server busy")
			return
		}
		if r.URL.Path == "/v1/events" || strings.HasPrefix(r.URL.Path, "/v1/replays/") || strings.HasPrefix(r.URL.Path, "/v1/maps/") {
			h.ServeHTTP(w, r)
			return
		}
		if r.URL.Path == "/v1/maps" {
			r = r.WithContext(context.WithValue(r.Context(), transferControllerKey{}, http.NewResponseController(w)))
		}
		b := &responseBuffer{header: make(http.Header)}
		h.ServeHTTP(b, r)
		for k, v := range b.header {
			w.Header()[k] = v
		}
		_ = http.NewResponseController(w).SetWriteDeadline(time.Now().Add(5 * time.Second))
		if b.status == 0 {
			b.status = 200
		}
		if b.Len() > 1024 && strings.Contains(r.Header.Get("Accept-Encoding"), "gzip") {
			w.Header().Set("Content-Encoding", "gzip")
			w.Header().Add("Vary", "Accept-Encoding")
			w.WriteHeader(b.status)
			z, _ := gzip.NewWriterLevel(w, gzip.BestSpeed)
			_, _ = z.Write(b.Bytes())
			_ = z.Close()
			return
		}
		w.WriteHeader(b.status)
		_, _ = w.Write(b.Bytes())
	})
}

func serve(ctx context.Context, addr, cert, key string, h http.Handler) error {
	host, _, err := net.SplitHostPort(addr)
	if err != nil {
		return err
	}
	if (cert == "") != (key == "") {
		return errors.New("both TLS certificate and key are required")
	}
	if cert == "" && !loopbackHost(host) {
		return errors.New("public HTTP requires TLS; bind localhost for local development")
	}
	srv := &http.Server{Addr: addr, Handler: bounded(h), ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second, IdleTimeout: 60 * time.Second, MaxHeaderBytes: 8192}
	go func() {
		<-ctx.Done()
		c, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = srv.Shutdown(c)
	}()
	log.Printf("listening on %s (TLS=%v)", addr, cert != "")
	if cert != "" {
		err = srv.ListenAndServeTLS(cert, key)
	} else {
		err = srv.ListenAndServe()
	}
	if errors.Is(err, http.ErrServerClosed) {
		return nil
	}
	return err
}
func main() {
	defer finishReplayRecordings()
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "usage: war1-service auth|game|directory|audit-map [flags]")
		os.Exit(2)
	}
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt)
	defer cancel()
	var err error
	switch os.Args[1] {
	case "prepare-war2":
		err = runPrepareWar2(ctx, os.Args[2:])
	case "locate-war2":
		err = runLocateWar2(os.Args[2:])
	case "audit-map":
		err = runMapAudit(os.Args[2:])
	case "auth":
		err = runAuth(ctx, os.Args[2:])
	case "directory":
		err = runDirectory(ctx, os.Args[2:])
	case "game":
		err = runGame(ctx, os.Args[2:])
	case "bridge":
		err = runBridge(ctx, os.Args[2:])
	case "local-server":
		err = runLocalServer(os.Args[2:])
	case "prepare-media":
		err = runPrepareMedia(ctx, os.Args[2:])
	case "stream-media":
		err = runStreamMedia(ctx, os.Args[2:])
	default:
		err = errors.New("unknown service; choose auth, game or directory")
	}
	if err != nil {
		log.Print(err)
		finishReplayRecordings()
		os.Exit(1)
	}
}
func commonFlags(f *flag.FlagSet, defaultAddr string) (*string, *string, *string) {
	return f.String("listen", defaultAddr, "HTTP(S) listen address"), f.String("tls-cert", "", "TLS certificate PEM"), f.String("tls-key", "", "TLS private key PEM")
}
