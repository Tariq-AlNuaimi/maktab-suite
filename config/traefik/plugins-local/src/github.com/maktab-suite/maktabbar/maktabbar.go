// Package maktabbar is a Traefik middleware (run by Traefik's built-in Go interpreter)
// that adds the shared Maktab bar to the HTML pages of every app.
//
// It only touches top-level page loads (Sec-Fetch-Dest: document): never frames, API
// calls, downloads or WebSockets. The bar markup comes from a template file in which
// {{DOMAIN}} and {{APP}} are filled in, and every block wrapped in
// <!--bundle:NAME--> ... <!--/bundle--> is kept only when bundle NAME is enabled.
package maktabbar

import (
	"bytes"
	"context"
	"fmt"
	"net/http"
	"os"
	"regexp"
	"strconv"
	"strings"
)

// Pages larger than this are passed through unchanged.
const maxBody = 8 << 20

// Config is the middleware configuration (set through Docker labels).
type Config struct {
	Domain       string `json:"domain,omitempty"`
	App          string `json:"app,omitempty"`
	Bundles      string `json:"bundles,omitempty"`
	TemplateFile string `json:"templateFile,omitempty"`
	// Paths (prefixes) where the bar is not added, comma separated.
	SkipPaths string `json:"skipPaths,omitempty"`
}

// CreateConfig returns the default configuration.
func CreateConfig() *Config {
	return &Config{TemplateFile: "/etc/maktab/bar.html"}
}

type bar struct {
	next      http.Handler
	snippet   []byte
	skipPaths []string
}

var bundleBlock = regexp.MustCompile(`(?s)<!--bundle:([a-z0-9,-]+)-->(.*?)<!--/bundle-->`)

// New builds the middleware.
func New(_ context.Context, next http.Handler, cfg *Config, _ string) (http.Handler, error) {
	raw, err := os.ReadFile(cfg.TemplateFile)
	if err != nil {
		return nil, fmt.Errorf("maktabbar: read template: %w", err)
	}
	enabled := map[string]bool{}
	all := false
	for _, b := range strings.Split(cfg.Bundles, ",") {
		b = strings.TrimSpace(b)
		if b == "all" {
			all = true
		}
		if b != "" {
			enabled[b] = true
		}
	}
	html := bundleBlock.ReplaceAllStringFunc(string(raw), func(m string) string {
		parts := bundleBlock.FindStringSubmatch(m)
		for _, name := range strings.Split(parts[1], ",") {
			if all || enabled[name] {
				return parts[2]
			}
		}
		return ""
	})
	html = strings.ReplaceAll(html, "{{DOMAIN}}", cfg.Domain)
	html = strings.ReplaceAll(html, "{{APP}}", cfg.App)

	var skip []string
	for _, p := range strings.Split(cfg.SkipPaths, ",") {
		if p = strings.TrimSpace(p); p != "" {
			skip = append(skip, p)
		}
	}
	return &bar{next: next, snippet: []byte(html), skipPaths: skip}, nil
}

func (b *bar) ServeHTTP(rw http.ResponseWriter, req *http.Request) {
	if req.Method != http.MethodGet || req.Header.Get("Sec-Fetch-Dest") != "document" ||
		req.Header.Get("Upgrade") != "" || b.skipped(req.URL.Path) {
		b.next.ServeHTTP(rw, req)
		return
	}
	// Ask for an uncompressed page so it can be edited.
	req.Header.Del("Accept-Encoding")
	w := &bufWriter{rw: rw}
	b.next.ServeHTTP(w, req)
	w.finish(b.snippet)
}

func (b *bar) skipped(path string) bool {
	for _, p := range b.skipPaths {
		if strings.HasPrefix(path, p) {
			return true
		}
	}
	return false
}

// bufWriter holds back a successful, uncompressed HTML page; anything else streams through.
type bufWriter struct {
	rw        http.ResponseWriter
	status    int
	decided   bool
	buffering bool
	buf       bytes.Buffer
}

func (w *bufWriter) Header() http.Header { return w.rw.Header() }

func (w *bufWriter) WriteHeader(code int) {
	if w.decided {
		return
	}
	w.decided = true
	w.status = code
	h := w.rw.Header()
	if code == http.StatusOK && strings.HasPrefix(strings.ToLower(h.Get("Content-Type")), "text/html") &&
		h.Get("Content-Encoding") == "" {
		w.buffering = true
		return
	}
	w.rw.WriteHeader(code)
}

func (w *bufWriter) Write(p []byte) (int, error) {
	if !w.decided {
		w.WriteHeader(http.StatusOK)
	}
	if !w.buffering {
		return w.rw.Write(p)
	}
	if w.buf.Len()+len(p) > maxBody {
		// Too big to be a normal page: send what we have unchanged and stream the rest.
		w.buffering = false
		w.rw.WriteHeader(w.status)
		if _, err := w.rw.Write(w.buf.Bytes()); err != nil {
			return 0, err
		}
		w.buf.Reset()
		return w.rw.Write(p)
	}
	return w.buf.Write(p)
}

func (w *bufWriter) Flush() {
	if w.buffering {
		return
	}
	if f, ok := w.rw.(http.Flusher); ok {
		f.Flush()
	}
}

func (w *bufWriter) finish(snippet []byte) {
	if !w.decided || !w.buffering {
		return
	}
	body := w.buf.Bytes()
	lower := bytes.ToLower(body)
	if i := bytes.LastIndex(lower, []byte("</body>")); i >= 0 {
		out := make([]byte, 0, len(body)+len(snippet))
		out = append(out, body[:i]...)
		out = append(out, snippet...)
		body = append(out, body[i:]...)
	} else if bytes.Contains(lower, []byte("<html")) {
		body = append(body, snippet...)
	}
	h := w.rw.Header()
	h.Set("Content-Length", strconv.Itoa(len(body)))
	w.rw.WriteHeader(w.status)
	_, _ = w.rw.Write(body)
}
