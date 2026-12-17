package server

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"
)

func TestDrivePolicy(t *testing.T) {
	pass := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(204) })
	for _, h := range []http.Handler{driveWeb(pass), bridge(pass, "dummy")} {
		for _, p := range []string{"POST /v1/admin/accounts", "POST /account/api/links", "GET /l/foo", "DELETE /v1/files/abc", "POST /mcp", "PUT /v1/files/name?share=1", "GET /account/api/files/../links"} {
			m, path, _ := strings.Cut(p, " ")
			w := httptest.NewRecorder()
			h.ServeHTTP(w, httptest.NewRequest(m, path, nil))
			if w.Code != http.StatusNotFound && w.Code != http.StatusMethodNotAllowed {
				t.Fatal(p, w.Code)
			}
		}
	}
	for _, name := range []string{"upload_file", "read_file", "get_link", "delete_file", "save_file"} {
		if driveCall(name, json.RawMessage(`{"content":"x"}`)) {
			t.Fatal(name)
		}
	}
	for _, host := range []string{"files.oaiusercontent.com", "files.oaiusercontent.com.evil", "files.oaiusercontent.com@localhost", "127.0.0.1"} {
		if driveCall("save_file", json.RawMessage(fmt.Sprintf(`{"file":{"file_id":"a","download_url":"https://%s/x"}}`, host))) != (host == "files.oaiusercontent.com") {
			t.Fatal(host)
		}
	}
}

type driveTransport struct{ h http.Handler }

func (d driveTransport) RoundTrip(r *http.Request) (*http.Response, error) {
	w := httptest.NewRecorder()
	r.RemoteAddr = "127.0.0.1:12345"
	d.h.ServeHTTP(w, r)
	return w.Result(), nil
}

func TestDriveFlow(t *testing.T) {
	cfg := Config{DataDir: t.TempDir(), Metrics: "off", Accounts: true}
	cfg.ApplyDefaults()
	srv, admin, err := New(cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer srv.Close()
	srv.SetBaseURL("https://drive.test")
	e := &env{t: t, ts: &httptest.Server{URL: srv.BaseURL()}, srv: srv, admin: admin, client: &http.Client{Transport: driveTransport{srv.Handler()}}}
	_, key := e.createAgent("neko")
	_, other := e.createAgent("other")
	tools := hostedMCPRPC(t, e, key, "tools/list", map[string]any{})["tools"].([]any)
	if len(tools) != 2 {
		t.Fatal(tools)
	}
	seen := map[string]bool{}
	for _, raw := range tools {
		tool := raw.(map[string]any)
		name := tool["name"].(string)
		meta := tool["_meta"].(map[string]any)
		for _, declaration := range []map[string]any{tool, meta} {
			if !reflect.DeepEqual(declaration["securitySchemes"], []any{map[string]any{"type": "noauth"}}) {
				t.Fatal(name, declaration)
			}
		}
		if name == "save_file" {
			schema := tool["inputSchema"].(map[string]any)
			props := schema["properties"].(map[string]any)
			if len(props) != 1 || props["file"] == nil || !reflect.DeepEqual(meta["openai/fileParams"], []any{"file"}) || !reflect.DeepEqual(schema["required"], []any{"file"}) {
				t.Fatal(tool)
			}
		}
		seen[name] = true
	}
	if !seen["save_file"] || !seen["list_files"] {
		t.Fatal(seen)
	}
	data := bytes.Repeat([]byte{0, 255, 129, 9}, 16<<20)
	h := bridge(e.srv.Handler(), key)
	call := func(m, p string, b []byte) *httptest.ResponseRecorder {
		w := httptest.NewRecorder()
		r := httptest.NewRequest(m, p, bytes.NewReader(b))
		r.Header.Set("Authorization", "Bearer "+other)
		h.ServeHTTP(w, r)
		return w
	}
	w := call("PUT", "/v1/files?share=1", data)
	if w.Code/100 != 2 || !strings.Contains(w.Body.String(), hexOf(data)) || strings.Contains(w.Body.String(), "download_url") {
		t.Fatal(w.Code, w.Body.String())
	}
	p := "/v1/files/" + hexOf(data) + "/content"
	if got := call("GET", p, nil); got.Code != 200 || !bytes.Equal(data, got.Body.Bytes()) {
		t.Fatal(got.Code)
	}
	if resp, _ := e.do("GET", p, other, nil, ""); resp.StatusCode != 404 {
		t.Fatal(resp.StatusCode)
	}
	t.Log(len(data), hexOf(data))
}
