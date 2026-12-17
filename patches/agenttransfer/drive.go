package server

import (
	"bytes"
	"crypto/rand"
	"encoding/json"
	"net/http"
	"net/url"
	"path"
	"regexp"
	"strings"
)

func attachmentURL(u *url.URL) bool {
	return u != nil && u.Scheme == "https" && u.User == nil && u.Host == "files.oaiusercontent.com"
}

type attachment struct {
	URL  string `json:"download_url"`
	ID   string `json:"file_id"`
	Name string `json:"file_name"`
	MIME string `json:"mime_type"`
}

func validAttachment(raw json.RawMessage) bool {
	var args struct {
		File attachment `json:"file"`
	}
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.DisallowUnknownFields()
	if dec.Decode(&args) != nil || args.File.ID == "" {
		return false
	}
	u, err := url.Parse(args.File.URL)
	return err == nil && attachmentURL(u)
}

var driveInputs = map[string]func(json.RawMessage) bool{
	"save_file":  validAttachment,
	"list_files": func(json.RawMessage) bool { return true },
}

func driveCall(name string, raw json.RawMessage) bool {
	validate, ok := driveInputs[name]
	return ok && validate(raw)
}

func (s *Server) driveTools() []map[string]any {
	var tools []map[string]any
	for _, tool := range s.mcpToolList() {
		name, _ := tool["name"].(string)
		if _, ok := driveInputs[name]; !ok {
			continue
		}
		tools = append(tools, tool)
	}
	return tools
}

const sha256Pattern = "[0-9a-f]{64}"

var digest = regexp.MustCompile("^" + sha256Pattern + "$")
var contentPath = regexp.MustCompile("^/v1/files/" + sha256Pattern + "/content$")

func driveWeb(next http.Handler) http.Handler {
	mux := http.NewServeMux()
	for _, route := range []string{
		"GET /static/site/site.css", "GET /static/site/account.js", "GET /static/site/icon.svg",
		"GET /account", "GET /login", "POST /logout", "POST /account/agents",
		"POST /account/agents/{id}/remove", "GET /account/api/whoami",
	} {
		mux.Handle(route, next)
	}
	mux.HandleFunc("POST /login", func(w http.ResponseWriter, r *http.Request) {
		r.Body = http.MaxBytesReader(w, r.Body, 16384)
		if r.PostFormValue("password") == "" {
			http.NotFound(w, r)
			return
		}
		next.ServeHTTP(w, r)
	})
	for _, base := range []string{"/v1/files", "/account/api/files"} {
		mux.Handle("GET "+base, next)
		mux.HandleFunc("GET "+base+"/{sha}/content", func(w http.ResponseWriter, r *http.Request) {
			if !digest.MatchString(r.PathValue("sha")) {
				http.NotFound(w, r)
				return
			}
			next.ServeHTTP(w, r)
		})
		mux.HandleFunc("PUT "+base+"/{name}", func(w http.ResponseWriter, r *http.Request) {
			if r.URL.RawQuery != "" || strings.Contains(r.PathValue("name"), "/") {
				http.NotFound(w, r)
				return
			}
			next.ServeHTTP(w, r)
		})
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == "HEAD" || path.Clean(r.URL.Path) != r.URL.Path {
			http.NotFound(w, r)
			return
		}
		mux.ServeHTTP(w, r)
	})
}

func bridge(next http.Handler, key string) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		p := r.URL.Path
		switch {
		case r.Method == "GET" && (p == "/v1/files" || contentPath.MatchString(p)):
		case r.Method == "PUT" && p == "/v1/files":
			p = "/v1/files/" + rand.Text() + ".bin"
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
