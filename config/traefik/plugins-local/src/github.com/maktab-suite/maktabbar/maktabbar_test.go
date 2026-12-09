package maktabbar

import (
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

func newBar(t *testing.T, bundles string, next http.Handler) http.Handler {
	t.Helper()
	f := filepath.Join(t.TempDir(), "bar.html")
	tpl := `<i data-app="{{APP}}" href="https://{{DOMAIN}}/"></i><!--bundle:office--><b>drive</b><!--/bundle--><!--bundle:business,dev--><b>erp</b><!--/bundle-->`
	if err := os.WriteFile(f, []byte(tpl), 0o600); err != nil {
		t.Fatal(err)
	}
	cfg := CreateConfig()
	cfg.Domain, cfg.App, cfg.Bundles, cfg.TemplateFile, cfg.SkipPaths = "ex.om", "cloud", bundles, f, "/if/flow/"
	h, err := New(context.Background(), next, cfg, "t")
	if err != nil {
		t.Fatal(err)
	}
	return h
}

func page(ct string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Accept-Encoding") != "" {
			w.Header().Set("X-Saw-Encoding", "yes")
		}
		w.Header().Set("Content-Type", ct)
		w.Header().Set("Content-Length", "33")
		_, _ = w.Write([]byte("<html><body>hello</body></html>\n"))
	})
}

func get(h http.Handler, path, dest string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(http.MethodGet, path, nil)
	r.Header.Set("Accept-Encoding", "gzip")
	if dest != "" {
		r.Header.Set("Sec-Fetch-Dest", dest)
	}
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	return w
}

func TestInjectsIntoDocuments(t *testing.T) {
	w := get(newBar(t, "office", page("text/html; charset=utf-8")), "/", "document")
	body := w.Body.String()
	want := `<html><body>hello<i data-app="cloud" href="https://ex.om/"></i><b>drive</b></body></html>`
	if !strings.HasPrefix(body, want) {
		t.Fatalf("got %q", body)
	}
	if w.Header().Get("Content-Length") != strconv.Itoa(len(body)) {
		t.Fatalf("content-length %s for %d bytes", w.Header().Get("Content-Length"), len(body))
	}
	if w.Header().Get("X-Saw-Encoding") != "" {
		t.Fatal("Accept-Encoding should be removed for edited pages")
	}
}

func TestBundles(t *testing.T) {
	if b := get(newBar(t, "dev", page("text/html")), "/", "document").Body.String(); !strings.Contains(b, "erp") || strings.Contains(b, "drive") {
		t.Fatalf("dev: %q", b)
	}
	if b := get(newBar(t, "all", page("text/html")), "/", "document").Body.String(); !strings.Contains(b, "erp") || !strings.Contains(b, "drive") {
		t.Fatalf("all: %q", b)
	}
}

func TestLeavesOtherResponsesAlone(t *testing.T) {
	cases := []struct{ name, ct, dest, path string }{
		{"iframe", "text/html", "iframe", "/"},
		{"api", "text/html", "empty", "/"},
		{"no fetch metadata", "text/html", "", "/"},
		{"json document", "application/json", "document", "/"},
		{"skipped path", "text/html", "document", "/if/flow/x/"},
	}
	for _, c := range cases {
		w := get(newBar(t, "office", page(c.ct)), c.path, c.dest)
		if strings.Contains(w.Body.String(), "data-app") {
			t.Errorf("%s: bar added", c.name)
		}
	}
}
