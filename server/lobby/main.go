// Flagline room service.
//
// One public HTTP port. Players create a room (POST /api/rooms) and get a
// short code. Each room is its own headless Flagline server process on a
// private port; WebSocket connections to /play/<CODE> are forwarded to it.
// A room's server quits by itself once it has been empty for a while
// (--idle-exit), and the room disappears with it.
//
//	GET  /healthz           "ok"
//	POST /api/rooms         {"code": "KXQ7P"}
//	GET  /api/rooms/<CODE>  200 if the room exists, 404 if not
//	GET  /r/<CODE>          a page telling people how to join (for shared links)
//	GET  /play/<CODE>       WebSocket, forwarded to the room's game server
package main

import (
	"bufio"
	"crypto/rand"
	"encoding/json"
	"fmt"
	"html"
	"io"
	"log"
	"math/big"
	"net"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"sync"
	"time"
)

// No 0/O, 1/I/L: codes get read aloud and typed.
const codeAlphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
const codeLength = 5

type config struct {
	listen      string
	godot       string
	gamePath    string
	portMin     int
	maxRooms    int
	idleExit    int
	perIPWindow time.Duration
	perIPRooms  int
}

type room struct {
	code    string
	port    int
	created time.Time
	proxy   *httputil.ReverseProxy
}

type service struct {
	cfg     config
	mu      sync.Mutex
	rooms   map[string]*room
	ports   map[int]bool
	created map[string][]time.Time // client IP -> recent room creations
}

func env(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}

func envInt(key string, def int) int {
	if v, err := strconv.Atoi(os.Getenv(key)); err == nil {
		return v
	}
	return def
}

func main() {
	cfg := config{
		listen:      ":" + env("PORT", "8080"),
		godot:       env("GODOT", "godot"),
		gamePath:    env("GAME_PATH", "/game"),
		portMin:     envInt("ROOM_PORT_MIN", 10000),
		maxRooms:    envInt("MAX_ROOMS", 20),
		idleExit:    envInt("ROOM_IDLE_EXIT", 300),
		perIPWindow: 10 * time.Minute,
		perIPRooms:  envInt("ROOMS_PER_IP", 5),
	}
	s := &service{cfg: cfg, rooms: map[string]*room{}, ports: map[int]bool{}, created: map[string][]time.Time{}}

	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) { io.WriteString(w, "ok\n") })
	mux.HandleFunc("POST /api/rooms", s.createRoom)
	mux.HandleFunc("GET /api/rooms/{code}", s.getRoom)
	mux.HandleFunc("GET /r/{code}", s.roomPage)
	mux.HandleFunc("GET /play/{code}", s.play)
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) {
		io.WriteString(w, "Flagline game server. Open Flagline and use Create online room or Join.\n")
	})

	log.Printf("room service on %s (max %d rooms, idle exit %ds)", cfg.listen, cfg.maxRooms, cfg.idleExit)
	srv := &http.Server{Addr: cfg.listen, Handler: mux, ReadHeaderTimeout: 10 * time.Second}
	log.Fatal(srv.ListenAndServe())
}

func clientIP(r *http.Request) string {
	// Tailscale Funnel and most proxies set X-Forwarded-For.
	if f := r.Header.Get("X-Forwarded-For"); f != "" {
		return strings.TrimSpace(strings.Split(f, ",")[0])
	}
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(v)
}

func normCode(c string) string {
	return strings.ToUpper(strings.TrimSpace(c))
}

func (s *service) createRoom(w http.ResponseWriter, r *http.Request) {
	ip := clientIP(r)
	s.mu.Lock()
	now := time.Now()
	recent := s.created[ip][:0]
	for _, t := range s.created[ip] {
		if now.Sub(t) < s.cfg.perIPWindow {
			recent = append(recent, t)
		}
	}
	s.created[ip] = recent
	if len(recent) >= s.cfg.perIPRooms {
		s.mu.Unlock()
		writeJSON(w, http.StatusTooManyRequests, map[string]string{"error": "Too many rooms created. Try again in a few minutes."})
		return
	}
	if len(s.rooms) >= s.cfg.maxRooms {
		s.mu.Unlock()
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "The server is full. Try again later."})
		return
	}
	code := s.newCode()
	port := s.cfg.portMin
	for s.ports[port] {
		port++
	}
	s.ports[port] = true
	s.created[ip] = append(s.created[ip], now)
	s.mu.Unlock()

	if err := s.startServer(code, port); err != nil {
		log.Printf("room %s: start failed: %v", code, err)
		s.mu.Lock()
		delete(s.ports, port)
		s.mu.Unlock()
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "Couldn't start a game server."})
		return
	}
	log.Printf("room %s: created on port %d for %s", code, port, ip)
	writeJSON(w, http.StatusOK, map[string]string{"code": code})
}

// Call with s.mu held.
func (s *service) newCode() string {
	for {
		b := make([]byte, codeLength)
		for i := range b {
			n, _ := rand.Int(rand.Reader, big.NewInt(int64(len(codeAlphabet))))
			b[i] = codeAlphabet[n.Int64()]
		}
		if _, taken := s.rooms[string(b)]; !taken {
			return string(b)
		}
	}
}

func (s *service) startServer(code string, port int) error {
	cmd := exec.Command(s.cfg.godot, "--headless", "--path", s.cfg.gamePath, "--",
		"--server", "--port="+strconv.Itoa(port), "--idle-exit="+strconv.Itoa(s.cfg.idleExit))
	out, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	cmd.Stderr = cmd.Stdout
	if err := cmd.Start(); err != nil {
		return err
	}
	go func() {
		sc := bufio.NewScanner(out)
		for sc.Scan() {
			log.Printf("room %s | %s", code, sc.Text())
		}
	}()

	target, _ := url.Parse(fmt.Sprintf("http://127.0.0.1:%d", port))
	proxy := httputil.NewSingleHostReverseProxy(target)
	base := proxy.Director
	proxy.Director = func(req *http.Request) {
		base(req)
		req.URL.Path = "/" // the game server doesn't care about the path
	}
	rm := &room{code: code, port: port, created: time.Now(), proxy: proxy}

	// Wait until the game server accepts connections.
	ready := false
	for i := 0; i < 100; i++ {
		c, err := net.DialTimeout("tcp", target.Host, 200*time.Millisecond)
		if err == nil {
			c.Close()
			ready = true
			break
		}
		if cmd.ProcessState != nil {
			break
		}
		time.Sleep(200 * time.Millisecond)
	}
	if !ready {
		cmd.Process.Kill()
		cmd.Wait()
		return fmt.Errorf("game server didn't start listening")
	}

	s.mu.Lock()
	s.rooms[code] = rm
	s.mu.Unlock()
	go func() {
		err := cmd.Wait()
		s.mu.Lock()
		delete(s.rooms, code)
		delete(s.ports, port)
		s.mu.Unlock()
		log.Printf("room %s: closed (%v, open %s)", code, err, time.Since(rm.created).Round(time.Second))
	}()
	return nil
}

func (s *service) lookup(code string) *room {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.rooms[normCode(code)]
}

func (s *service) getRoom(w http.ResponseWriter, r *http.Request) {
	if s.lookup(r.PathValue("code")) == nil {
		writeJSON(w, http.StatusNotFound, map[string]string{"error": "No room with that code."})
		return
	}
	writeJSON(w, http.StatusOK, map[string]string{"code": normCode(r.PathValue("code"))})
}

func (s *service) roomPage(w http.ResponseWriter, r *http.Request) {
	code := html.EscapeString(normCode(r.PathValue("code")))
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	fmt.Fprintf(w, `<!DOCTYPE html><html><head><meta charset="utf-8"><title>Flagline room %[1]s</title>
<style>body{font-family:system-ui,sans-serif;background:#141826;color:#e8ecf5;max-width:560px;margin:60px auto;padding:0 20px;line-height:1.5}
code{background:#232a3d;padding:2px 6px;border-radius:4px}a{color:#4cc3ff}</style></head><body>
<h1>Flagline room %[1]s</h1>
<p>Open Flagline, paste this page's address into the <b>Join</b> box on the main menu, and click Join.</p>
<p>Don't have the game? Download it from the <a href="https://github.com/djzevenbergen/flagline/releases/latest">releases page</a>.</p>
</body></html>`, code)
}

func (s *service) play(w http.ResponseWriter, r *http.Request) {
	rm := s.lookup(r.PathValue("code"))
	if rm == nil {
		http.Error(w, "no such room", http.StatusNotFound)
		return
	}
	rm.proxy.ServeHTTP(w, r)
}
