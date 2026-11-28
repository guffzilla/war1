package main

import (
	"bytes"
	"compress/gzip"
	"encoding/binary"
	"encoding/json"
	"errors"
	"io"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"sync"
	"time"
)

const replayMagic = "WCAREPLAY1\n"
const replayMaxFrame = 8 << 20
const replayMaxFile = 1 << 30

type replayHeader struct {
	Version        int             `json:"version"`
	MatchID        string          `json:"match_id,omitempty"`
	GameID         string          `json:"game_id"`
	ContentProfile string          `json:"content_profile"`
	SimulationID   string          `json:"simulation_id"`
	Created        string          `json:"created"`
	Lobby          json.RawMessage `json:"lobby"`
}
type replayFrame struct {
	Tick       uint64          `json:"tick"`
	ViewTick   uint64          `json:"view_tick"`
	WinnerTeam int             `json:"winner_team"`
	Finished   bool            `json:"finished"`
	View       json.RawMessage `json:"view"`
	Chat       []chatLine      `json:"chat"`
}
type replayWrite struct {
	MS   uint64
	Data []byte
}
type replayRecorder struct {
	mu     sync.Mutex
	closed bool
	queue  chan replayWrite
	done   chan struct{}
}

var replayWriters = struct {
	sync.Mutex
	closing bool
	active  map[*replayRecorder]bool
}{active: make(map[*replayRecorder]bool)}

func finishReplayRecordings() {
	replayWriters.Lock()
	replayWriters.closing = true
	active := make([]*replayRecorder, 0, len(replayWriters.active))
	for recorder := range replayWriters.active {
		active = append(active, recorder)
	}
	replayWriters.Unlock()
	for _, recorder := range active {
		recorder.close()
	}
	for _, recorder := range active {
		<-recorder.done
	}
}

func replayExtension(game string) string {
	if game == gameWarcraft2 {
		return ".wca2"
	}
	return ".wca1"
}
func defaultReplayDirectory() string {
	if configured := os.Getenv("WRA_REPLAY_DIR"); configured != "" {
		if absolute, err := filepath.Abs(configured); err == nil {
			return absolute
		}
	}
	if directory, err := os.UserConfigDir(); err == nil {
		return filepath.Join(directory, "Warcraft Arena", "Replays")
	}
	return filepath.Join("runtime", "replays")
}

func openReplayFolder() error {
	directory := defaultReplayDirectory()
	if err := os.MkdirAll(directory, 0700); err != nil {
		return err
	}
	var command *exec.Cmd
	switch runtime.GOOS {
	case "windows":
		command = exec.Command("explorer.exe", directory)
	case "darwin":
		command = exec.Command("open", directory)
	default:
		command = exec.Command("xdg-open", directory)
	}
	if err := command.Start(); err != nil {
		return err
	}
	go command.Wait()
	return nil
}
func newReplayRecorder(directory string, header replayHeader) (*replayRecorder, error) {
	if err := os.MkdirAll(directory, 0700); err != nil {
		return nil, err
	}
	finalPath := filepath.Join(directory, time.Now().UTC().Format("20060102-150405")+"-"+token()[:12]+replayExtension(header.GameID))
	file, err := os.OpenFile(finalPath+".part", os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if err != nil {
		return nil, err
	}
	data, err := json.Marshal(header)
	if err != nil || len(data) > 256<<10 {
		file.Close()
		return nil, errors.New("replay header is too large")
	}
	prefix := append([]byte(replayMagic), make([]byte, 4)...)
	binary.LittleEndian.PutUint32(prefix[len(replayMagic):], uint32(len(data)))
	if _, err = file.Write(append(prefix, data...)); err != nil {
		file.Close()
		return nil, err
	}
	recorder := &replayRecorder{queue: make(chan replayWrite, 8), done: make(chan struct{})}
	replayWriters.Lock()
	if replayWriters.closing {
		replayWriters.Unlock()
		file.Close()
		os.Remove(finalPath + ".part")
		return nil, errors.New("replay recorder is shutting down")
	}
	replayWriters.active[recorder] = true
	replayWriters.Unlock()
	go func() {
		defer func() {
			replayWriters.Lock()
			delete(replayWriters.active, recorder)
			replayWriters.Unlock()
			close(recorder.done)
		}()
		written := int64(len(prefix) + len(data))
		failed := false
		for frame := range recorder.queue {
			if failed {
				continue
			}
			var compressed bytes.Buffer
			compressor, _ := gzip.NewWriterLevel(&compressed, gzip.BestSpeed)
			_, err := compressor.Write(frame.Data)
			closeErr := compressor.Close()
			if err == nil {
				err = closeErr
			}
			if len(frame.Data) > replayMaxFrame || compressed.Len() > replayMaxFrame || written+int64(compressed.Len())+12 > replayMaxFile {
				err = errors.New("replay recording size limit reached")
			}
			if err == nil {
				var record [12]byte
				binary.LittleEndian.PutUint64(record[:8], frame.MS)
				binary.LittleEndian.PutUint32(record[8:], uint32(compressed.Len()))
				_, err = file.Write(record[:])
				if err == nil {
					_, err = file.Write(compressed.Bytes())
				}
				if err == nil {
					written += int64(12 + compressed.Len())
				} else {
					_ = file.Truncate(written)
				}
			}
			if err != nil {
				log.Printf("Replay recording stopped: %v", err)
				failed = true
			}
		}
		// Files become shareable only after all queued samples are finalized.
		syncErr := file.Sync()
		closeErr := file.Close()
		if syncErr == nil && closeErr == nil {
			if err := os.Rename(finalPath+".part", finalPath); err != nil {
				log.Printf("Cannot finalize replay: %v", err)
			}
		} else {
			log.Printf("Replay remains incomplete: sync=%v close=%v", syncErr, closeErr)
		}
	}()
	return recorder, nil
}
func (r *replayRecorder) append(ms uint64, frame replayFrame) {
	data, err := json.Marshal(frame)
	if err != nil {
		return
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.closed {
		return
	}
	select {
	case r.queue <- replayWrite{ms, data}:
	default:
		// Recording cannot stall the authoritative match. A slower disk may
		// omit intermediate visual samples; timestamps preserve match time.
		log.Printf("Replay recording queue is full; visual sample omitted")
	}
}
func (r *replayRecorder) close() {
	if r == nil {
		return
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	if !r.closed {
		r.closed = true
		close(r.queue)
	}
}
func (g *gameService) startRecording() {
	if g.replayDirectory == "" {
		return
	}
	lobby := g.publicLobby().(map[string]any)
	// Record public player chat and match information, never observer rosters,
	// allied chat, auth/session tokens or original installation assets.
	lobby["observers"] = []observerEntry{}
	data, _ := json.Marshal(lobby)
	matchID := ""
	if g.rankedMatch != nil {
		matchID = g.rankedMatch.MatchID
	}
	recorder, err := newReplayRecorder(g.replayDirectory, replayHeader{Version: 1, MatchID: matchID, GameID: g.gameID, ContentProfile: g.contentProfile, SimulationID: g.simulationID, Created: time.Now().UTC().Format(time.RFC3339), Lobby: data})
	if err != nil {
		log.Printf("Cannot record replay: %v", err)
		return
	}
	g.recorder = recorder
	g.recordMS = 0
	g.recordNextMS = 0
}
func (g *gameService) recordReply(result workerReply) {
	if g.recorder == nil {
		return
	}
	g.recordMS += uint64(max(0, g.recordNextMS))
	g.recordNextMS = result.NextMS
	if len(result.ObserverView) > 0 {
		chat := make([]chatLine, 0, len(g.chat))
		for _, line := range g.chat {
			if !line.Allies && !line.Observers {
				chat = append(chat, line)
			}
		}
		g.recorder.append(g.recordMS, replayFrame{result.Tick, result.Tick, result.WinnerTeam, result.Finished, result.ObserverView, chat})
	}
	if result.Finished {
		g.recorder.close()
		g.recorder = nil
	}
}

type replayIndex struct {
	MS     uint64
	Offset int64
	Bytes  uint32
}
type replayStatus struct {
	Generation  uint64  `json:"generation"`
	Active      bool    `json:"active"`
	Paused      bool    `json:"paused"`
	Speed       float64 `json:"speed"`
	PositionMS  uint64  `json:"position_ms"`
	DurationMS  uint64  `json:"duration_ms"`
	Frame       int     `json:"frame"`
	TotalFrames int     `json:"total_frames"`
}
type replaySession struct {
	generation  uint64
	file        *os.File
	header      replayHeader
	index       []replayIndex
	position    float64
	speed       float64
	paused      bool
	updated     time.Time
	cachedIndex int
	cachedFrame replayFrame
}

func readReplayHeader(file *os.File) (replayHeader, error) {
	var header replayHeader
	magic := make([]byte, len(replayMagic)+4)
	if _, err := io.ReadFull(file, magic); err != nil || string(magic[:len(replayMagic)]) != replayMagic {
		return header, errors.New("not a Warcraft Arena replay")
	}
	length := binary.LittleEndian.Uint32(magic[len(replayMagic):])
	if length == 0 || length > 256<<10 {
		return header, errors.New("invalid replay header length")
	}
	data := make([]byte, int(length))
	if _, err := io.ReadFull(file, data); err != nil {
		return header, err
	}
	if json.Unmarshal(data, &header) != nil || header.Version != 1 || !validContent(header.ContentProfile, header.SimulationID) || (header.GameID != gameWarcraft1 && header.GameID != gameWarcraft2) {
		return header, errors.New("unsupported or invalid replay header")
	}
	var lobby struct {
		Game       string `json:"game_id"`
		Protocol   int    `json:"protocol"`
		Simulation string `json:"simulation_id"`
		Profile    string `json:"content_profile"`
	}
	if json.Unmarshal(header.Lobby, &lobby) != nil || lobby.Game != header.GameID || lobby.Protocol != protocol || lobby.Simulation != header.SimulationID || lobby.Profile != header.ContentProfile {
		return header, errors.New("inconsistent replay identity")
	}
	return header, nil
}
func openReplay(path, game, profile, simulation string) (*replaySession, error) {
	if !strings.EqualFold(filepath.Ext(path), replayExtension(game)) {
		return nil, errors.New("replay extension belongs to a different game")
	}
	file, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	success := false
	defer func() {
		if !success {
			file.Close()
		}
	}()
	info, err := file.Stat()
	if err != nil || !info.Mode().IsRegular() || info.Size() > replayMaxFile {
		return nil, errors.New("invalid replay file or size limit exceeded")
	}
	header, err := readReplayHeader(file)
	if err != nil {
		return nil, err
	}
	if header.GameID != game || header.ContentProfile != profile || header.SimulationID != simulation {
		return nil, errors.New("this replay requires a compatible game build and installation")
	}
	session := &replaySession{file: file, header: header, speed: 1, updated: time.Now(), cachedIndex: -1}
	for {
		var record [12]byte
		_, err := io.ReadFull(file, record[:])
		if err == io.EOF {
			break
		}
		if err != nil {
			return nil, errors.New("replay ends in a partial frame")
		}
		ms, size := binary.LittleEndian.Uint64(record[:8]), binary.LittleEndian.Uint32(record[8:])
		offset, _ := file.Seek(0, io.SeekCurrent)
		if len(session.index) == 0 && ms != 0 {
			return nil, errors.New("replay must begin at time zero")
		}
		if size == 0 || size > replayMaxFrame || offset+int64(size) > info.Size() || ms > 7*24*60*60*1000 || len(session.index) >= 2_000_000 {
			return nil, errors.New("invalid replay frame index")
		}
		if len(session.index) > 0 && ms <= session.index[len(session.index)-1].MS {
			return nil, errors.New("non-monotonic replay timestamps")
		}
		session.index = append(session.index, replayIndex{ms, offset, size})
		if _, err = file.Seek(int64(size), io.SeekCurrent); err != nil {
			return nil, err
		}
	}
	if len(session.index) == 0 {
		return nil, errors.New("replay contains no frames")
	}
	session.updated = time.Now()
	success = true
	return session, nil
}
func (s *replaySession) advance() {
	now := time.Now()
	if !s.paused {
		s.position += now.Sub(s.updated).Seconds() * 1000 * s.speed
	}
	s.updated = now
	duration := float64(s.index[len(s.index)-1].MS)
	s.position = max(0, min(s.position, duration))
	if s.position >= duration {
		s.paused = true
	}
}
func (s *replaySession) frameAtPosition() int {
	return max(0, sort.Search(len(s.index), func(i int) bool { return s.index[i].MS > uint64(s.position) })-1)
}
func (s *replaySession) state() (json.RawMessage, error) {
	s.advance()
	index := s.frameAtPosition()
	if s.cachedIndex != index {
		entry := s.index[index]
		compressed := make([]byte, int(entry.Bytes))
		if _, err := s.file.ReadAt(compressed, entry.Offset); err != nil {
			return nil, err
		}
		reader, err := gzip.NewReader(bytes.NewReader(compressed))
		if err != nil {
			return nil, errors.New("damaged replay frame")
		}
		data, err := io.ReadAll(io.LimitReader(reader, replayMaxFrame+1))
		reader.Close()
		var frame replayFrame
		if err != nil || len(data) > replayMaxFrame || json.Unmarshal(data, &frame) != nil || len(frame.View) == 0 {
			return nil, errors.New("damaged or oversized replay snapshot")
		}
		s.cachedFrame = frame
		s.cachedIndex = index
	}
	frame := s.cachedFrame
	var lobby map[string]any
	if json.Unmarshal(s.header.Lobby, &lobby) != nil {
		return nil, errors.New("invalid replay lobby")
	}
	lobby["running"] = !frame.Finished
	lobby["finished"] = frame.Finished
	lobby["error"] = ""
	status := replayStatus{s.generation, true, s.paused, s.speed, uint64(s.position), s.index[len(s.index)-1].MS, index, len(s.index)}
	data, err := json.Marshal(map[string]any{"lobby": lobby, "seat": 8, "role": "observer", "tick": frame.Tick, "view_tick": frame.ViewTick, "winner_team": frame.WinnerTeam, "view": frame.View, "has_view": len(frame.View) > 0 && string(frame.View) != "null", "chat": frame.Chat, "replay": status})
	return data, err
}
func (s *replaySession) control(data json.RawMessage) error {
	var request struct {
		Action     string  `json:"action"`
		PositionMS int64   `json:"position_ms"`
		Speed      float64 `json:"speed"`
	}
	if json.Unmarshal(data, &request) != nil {
		return errors.New("invalid replay control")
	}
	s.advance()
	switch request.Action {
	case "pause":
		s.paused = true
	case "play":
		if s.position >= float64(s.index[len(s.index)-1].MS) {
			s.position = 0
		}
		s.paused = false
	case "toggle":
		s.paused = !s.paused
		if !s.paused && s.position >= float64(s.index[len(s.index)-1].MS) {
			s.position = 0
		}
	case "seek":
		s.generation++
		s.position = float64(request.PositionMS)
	case "skip":
		s.generation++
		s.position += float64(request.PositionMS)
	case "restart":
		s.generation++
		s.position = 0
	case "step":
		s.generation++
		i := min(s.frameAtPosition()+1, len(s.index)-1)
		s.position = float64(s.index[i].MS)
		s.paused = true
	case "speed":
		if request.Speed != 0.5 && request.Speed != 1 && request.Speed != 2 && request.Speed != 4 && request.Speed != 8 {
			return errors.New("unsupported replay speed")
		}
		s.speed = request.Speed
	default:
		return errors.New("unknown replay control")
	}
	s.position = max(0, min(s.position, float64(s.index[len(s.index)-1].MS)))
	return nil
}

type replayListing struct {
	Name    string `json:"name"`
	Path    string `json:"path"`
	Created string `json:"created"`
	MatchID string `json:"match_id,omitempty"`
}

func listReplays(game string) []replayListing {
	entries, _ := os.ReadDir(defaultReplayDirectory())
	result := make([]replayListing, 0)
	for _, entry := range entries {
		if entry.IsDir() || !strings.EqualFold(filepath.Ext(entry.Name()), replayExtension(game)) {
			continue
		}
		path := filepath.Join(defaultReplayDirectory(), entry.Name())
		file, err := os.Open(path)
		if err != nil {
			continue
		}
		header, err := readReplayHeader(file)
		file.Close()
		if err != nil || header.GameID != game {
			continue
		}
		result = append(result, replayListing{Name: entry.Name(), Path: path, Created: header.Created, MatchID: header.MatchID})
	}
	sort.Slice(result, func(i, j int) bool { return result[i].Name > result[j].Name })
	if len(result) > 128 {
		result = result[:128]
	}
	return result
}
