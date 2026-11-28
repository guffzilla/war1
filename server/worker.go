package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"io"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

type workerReply struct {
	Warnings       []string          `json:"warnings"`
	SkippedMaps    int               `json:"skipped_maps"`
	OK             bool              `json:"ok"`
	Error          string            `json:"error"`
	Protocol       int               `json:"protocol"`
	GameID         string            `json:"game_id"`
	ContentProfile string            `json:"content_profile"`
	SimulationID   string            `json:"simulation_id"`
	Tick           uint64            `json:"tick"`
	NextMS         int               `json:"next_ms"`
	Layout         string            `json:"layout"`
	MapID          string            `json:"map_id"`
	Finished       bool              `json:"finished"`
	WinnerTeam     int               `json:"winner_team"`
	TeamsAlive     [8]bool           `json:"teams_alive"`
	TeamsStatus    bool              `json:"teams_status"`
	Accepted       []bool            `json:"accepted"`
	Views          []json.RawMessage `json:"views"`
	Maps           []workerMap       `json:"maps"`
	ObserverView   json.RawMessage   `json:"observer_view"`
}
type workerMap struct {
	Path       string     `json:"path,omitempty"`
	Format     string     `json:"format,omitempty"`
	ID         string     `json:"id"`
	Preview    mapPreview `json:"preview"`
	Index      int        `json:"index"`
	Name       string     `json:"name"`
	Slots      [8]bool    `json:"slots"`
	StartSlots [8]bool    `json:"start_slots"`
	Races      [8]uint8   `json:"races"`
}

func (m *workerMap) slotsForArmy(army uint8) [8]bool {
	if army == 1 {
		return m.StartSlots
	}
	return m.Slots
}

type matchWorker struct {
	mu                           sync.Mutex
	input                        io.WriteCloser
	replies                      chan []byte
	cmd                          *exec.Cmd
	cancel                       context.CancelFunc
	contentProfile, simulationID string
	gameID                       string
}

func startWorker(parent context.Context, path, dataDir, gameID string) (*matchWorker, error) {
	full, e := filepath.Abs(path)
	if e != nil {
		return nil, e
	}
	ctx, cancel := context.WithCancel(parent)
	args := []string{"--server-worker", "--worker-game=" + gameID}
	if dataDir != "" {
		d, e := filepath.Abs(dataDir)
		if e != nil {
			cancel()
			return nil, e
		}
		args = append(args, "--data-dir="+d)
	}
	cmd := exec.CommandContext(ctx, full, args...)
	hideChildWindow(cmd)
	// The simulation does not need service or identity-provider credentials.
	for _, entry := range os.Environ() {
		name := strings.ToUpper(strings.SplitN(entry, "=", 2)[0])
		if name != "WRA_DIRECTORY_KEY" && name != "WRA_AUTH_SERVICE_KEY" && name != "WRA_GOOGLE_CLIENT_SECRET" && name != "WRA_DISCORD_CLIENT_SECRET" {
			cmd.Env = append(cmd.Env, entry)
		}
	}
	cmd.Dir = filepath.Dir(full)
	cmd.Stderr = os.Stderr
	in, e := cmd.StdinPipe()
	if e != nil {
		cancel()
		return nil, e
	}
	out, e := cmd.StdoutPipe()
	if e != nil {
		in.Close()
		cancel()
		return nil, e
	}
	if e = cmd.Start(); e != nil {
		in.Close()
		cancel()
		return nil, e
	}
	releaseJob, e := ownChildProcess(cmd)
	if e != nil {
		_ = cmd.Process.Kill()
		_ = cmd.Wait()
		in.Close()
		cancel()
		return nil, e
	}
	w := &matchWorker{input: in, replies: make(chan []byte, 1), cmd: cmd, cancel: cancel, gameID: gameID}
	go func() {
		defer releaseJob()
		defer close(w.replies)
		s := bufio.NewScanner(out)
		// W2 can return nine 256x256 views (eight players plus observers).
		// The private worker envelope is larger than a single client's view.
		s.Buffer(make([]byte, 65536), 64<<20)
		for s.Scan() {
			line := s.Text()
			if strings.HasPrefix(line, "@arena ") || strings.HasPrefix(line, "@war1 ") {
				data := []byte(strings.TrimPrefix(strings.TrimPrefix(line, "@arena "), "@war1 "))
				select {
				case w.replies <- data:
				case <-ctx.Done():
					return
				}
			} else {
				log.Printf("Odin worker: %s", line)
			}
		}
		if e := s.Err(); e != nil {
			log.Printf("worker output: %v", e)
		}
	}()
	go func() {
		e := cmd.Wait()
		if e != nil && ctx.Err() == nil {
			log.Printf("worker exited: %v", e)
		}
		cancel()
	}()
	return w, nil
}
func (w *matchWorker) call(ctx context.Context, in any) (workerReply, error) {
	w.mu.Lock()
	defer w.mu.Unlock()
	// Cancellation also closes stdin, interrupting a blocked pipe write.
	callContext, cancel := context.WithTimeout(ctx, 30*time.Second)
	defer cancel()
	stopCancel := context.AfterFunc(callContext, w.close)
	defer stopCancel()
	data, e := json.Marshal(in)
	if e != nil {
		return workerReply{}, e
	}
	// Requests are bounded by the gateway; the worker enforces 64 KiB too.
	if len(data) > 65534 {
		return workerReply{}, errors.New("worker request too large")
	}
	if _, e = w.input.Write(append(data, '\n')); e != nil {
		return workerReply{}, e
	}
	timeout := time.NewTimer(30 * time.Second)
	defer timeout.Stop()
	select {
	case data, ok := <-w.replies:
		if !ok {
			return workerReply{}, errors.New("simulation worker disconnected")
		}
		var r workerReply
		if e = json.Unmarshal(data, &r); e != nil {
			return r, e
		}
		if !r.OK {
			return r, errors.New(r.Error)
		}
		if r.GameID != w.gameID {
			return r, errors.New("worker game identity mismatch")
		}
		if r.Protocol != protocol {
			return r, errors.New("worker protocol mismatch")
		}
		if !validContent(r.ContentProfile, r.SimulationID) {
			return r, errors.New("worker content identity is missing or invalid")
		}
		if w.contentProfile == "" {
			w.contentProfile, w.simulationID = r.ContentProfile, r.SimulationID
		} else if r.ContentProfile != w.contentProfile || r.SimulationID != w.simulationID {
			return r, errors.New("worker content identity changed")
		}
		return r, nil
	case <-timeout.C:
		w.close()
		return workerReply{}, errors.New("simulation worker timed out")
	case <-callContext.Done():
		w.close()
		return workerReply{}, callContext.Err()
	}
}
func (w *matchWorker) close() {
	w.cancel()
	_ = w.input.Close()
	if w.cmd.Process != nil {
		_ = w.cmd.Process.Kill()
	}
}
