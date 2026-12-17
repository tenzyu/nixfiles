package server

import (
	"fmt"
	"net"
	"net/http"
	"os"
	"strconv"
	"strings"
	"syscall"
	"time"
)

func peerIs(c *net.UnixConn, uid uint32) bool {
	raw, err := c.SyscallConn()
	if err != nil {
		return false
	}
	var peer *syscall.Ucred
	err = raw.Control(func(fd uintptr) { peer, _ = syscall.GetsockoptUcred(int(fd), syscall.SOL_SOCKET, syscall.SO_PEERCRED) })
	return err == nil && peer != nil && peer.Uid == uid
}

func driveSockets(next http.Handler, failed chan error) error {
	admin := http.NewServeMux()
	admin.Handle("POST /v1/admin/accounts", next)

	routes := map[string]http.Handler{"admin": admin}
	dir := os.Getenv("RUNTIME_DIRECTORY")
	if dir == "" {
		return fmt.Errorf("runtime directory required")
	}
	if k := strings.TrimSpace(os.Getenv("DRIVE_CHAT_KEY")); k != "" {
		chat := http.NewServeMux()
		chat.HandleFunc("POST /mcp", func(w http.ResponseWriter, r *http.Request) {
			r.Header.Set("Authorization", "Bearer "+k)
			next.ServeHTTP(w, r)
		})
		routes["chat"] = chat
	}
	if k := strings.TrimSpace(os.Getenv("DRIVE_SANDBOX_KEY")); k != "" {
		if err := os.MkdirAll(dir+"/bridge", 0700); err != nil {
			return err
		}
		if err := os.Chmod(dir+"/bridge", 0711); err != nil {
			return err
		}
		routes["bridge/sandbox"] = bridge(next, k)
	}
	for name, h := range routes {
		path := dir + "/" + name + ".sock"
		if err := os.Remove(path); err != nil && !os.IsNotExist(err) {
			return err
		}
		l, err := net.ListenUnix("unix", &net.UnixAddr{Name: path, Net: "unix"})
		if err != nil {
			return err
		}
		srv := &http.Server{Handler: h, ReadHeaderTimeout: 10 * time.Second, IdleTimeout: time.Minute}
		if name == "bridge/sandbox" {
			uid, err := strconv.ParseUint(os.Getenv("DRIVE_SANDBOX_UID"), 10, 32)
			if err != nil {
				return err
			}
			srv.ConnState = func(c net.Conn, state http.ConnState) {
				if state != http.StateNew {
					return
				}
				if !peerIs(c.(*net.UnixConn), uint32(uid)) {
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
