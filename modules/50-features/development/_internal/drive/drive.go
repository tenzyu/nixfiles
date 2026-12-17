package server

import (
	"crypto/rand"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/url"
	"os"
	"regexp"
	"strings"
	"syscall"
	"time"
)

func attachmentURL(u *url.URL) bool {
	return u != nil && u.Scheme == "https" && u.User == nil && u.Host == "files.oaiusercontent.com"
}

func driveCall(name string, raw json.RawMessage) bool {
	if name == "list_files" {
		return true
	}
	if name != "save_file" {
		return false
	}
	var args map[string]map[string]string
	if json.Unmarshal(raw, &args) != nil || len(args) != 1 {
		return false
	}
	f := args["file"]
	u, err := url.Parse(f["download_url"])
	return err == nil && f["file_id"] != "" && attachmentURL(u)
}

func (s *Server) driveTools() []map[string]any {
	var out []map[string]any
	for _, t := range s.mcpToolList() {
		switch t["name"] {
		case "save_file":
			schema := t["inputSchema"].(map[string]any)
			file := schema["properties"].(map[string]any)["file"]
			t["inputSchema"] = obj(map[string]any{"file": file}, "file")
			t["description"] = "Save one attached file to the shared drive."
		case "list_files":
		default:
			continue
		}
		// The private connector authenticates upstream and supplies the dedicated bearer.
		schemes := []map[string]any{{"type": "noauth"}}
		t["securitySchemes"] = schemes
		meta, _ := t["_meta"].(map[string]any)
		if meta == nil {
			meta = map[string]any{}
		}
		meta["securitySchemes"] = schemes
		t["_meta"] = meta
		out = append(out, t)
	}
	return out
}

var revokePath = regexp.MustCompile("^/account/agents/[A-Za-z0-9_-]+/remove$")
var contentPath = regexp.MustCompile("^/(v1|account/api)/files/[a-f0-9]{64}/content$")
var uploadPath = regexp.MustCompile("^/(v1|account/api)/files/[^/]+$")

func driveWeb(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		p := r.URL.Path
		if r.Method == "POST" && p == "/login" {
			r.Body = http.MaxBytesReader(w, r.Body, 16384)
			if r.PostFormValue("password") == "" {
				http.NotFound(w, r)
				return
			}
		}
		if r.Method == "PUT" && r.URL.RawQuery != "" {
			http.NotFound(w, r)
			return
		}
		switch r.Method + " " + p {
		case "GET /static/site/site.css", "GET /static/site/account.js", "GET /static/site/icon.svg", "GET /account", "GET /login", "POST /login", "POST /logout", "POST /account/agents", "GET /account/api/whoami", "GET /account/api/files", "GET /v1/files":
		default:
			if !(r.Method == "POST" && revokePath.MatchString(p) || r.Method == "GET" && contentPath.MatchString(p) || r.Method == "PUT" && uploadPath.MatchString(p) && !strings.HasSuffix(p, "/.") && !strings.HasSuffix(p, "/..")) {
				http.NotFound(w, r)
				return
			}
		}
		r.URL.RawPath = ""
		next.ServeHTTP(w, r)
	})
}

func bridge(next http.Handler, key string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		p := r.URL.Path
		switch {
		case r.Method == "GET" && (p == "/v1/files" || strings.HasPrefix(p, "/v1/") && contentPath.MatchString(p)):
		case r.Method == "PUT" && p == "/v1/files":
			p = fmt.Sprintf("/v1/files/%x.bin", rand.Text())
		default:
			http.NotFound(w, r)
			return
		}
		q, _ := http.NewRequestWithContext(r.Context(), r.Method, "http://localhost"+p, nil)
		q.Body = r.Body
		q.ContentLength = r.ContentLength
		q.Header.Set("Authorization", "Bearer "+key)
		q.Header.Set("Content-Type", "application/octet-stream")
		next.ServeHTTP(w, q)
	})
}

func (s *Server) driveSockets(next http.Handler, failed chan error) error {
	admin := http.NewServeMux()
	admin.Handle("POST /v1/admin/accounts", next)
	chat := http.NewServeMux()

	routes := map[string]http.Handler{"admin": admin}
	dir := os.Getenv("RUNTIME_DIRECTORY")
	if dir == "" {
		return fmt.Errorf("runtime directory required")
	}
	if k := strings.TrimSpace(os.Getenv("DRIVE_CHAT_KEY")); k != "" {
		chat.HandleFunc("POST /mcp", func(w http.ResponseWriter, r *http.Request) {
			r.Header.Set("Authorization", "Bearer "+k)
			next.ServeHTTP(w, r)
		})
		routes["chat"] = chat
	}
	if k := strings.TrimSpace(os.Getenv("DRIVE_SANDBOX_KEY")); k != "" {
		routes["sandbox"] = bridge(next, k)
	}
	for name, h := range routes {
		path := dir + "/" + name + ".sock"
		os.Remove(path)
		l, err := net.ListenUnix("unix", &net.UnixAddr{Name: path, Net: "unix"})
		if err != nil {
			return err
		}
		srv := &http.Server{Handler: h, ReadHeaderTimeout: 10 * time.Second, IdleTimeout: time.Minute}
		if name == "sandbox" {
			srv.ConnState = func(c net.Conn, state http.ConnState) {
				if state != http.StateNew {
					return
				}
				raw, e := c.(*net.UnixConn).SyscallConn()
				ok := false
				if e == nil {
					raw.Control(func(fd uintptr) {
						cred, e := syscall.GetsockoptUcred(int(fd), syscall.SOL_SOCKET, syscall.SO_PEERCRED)
						ok = e == nil && cred.Uid == 29871
					})
				}
				if !ok {
					c.Close()
				}
			}
			if err := os.Chmod(path, 0666); err != nil {
				return err
			}
		}
		go func() { failed <- srv.Serve(l) }()
	}
	return nil
}
