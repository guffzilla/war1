package main

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strconv"
	"time"
)

type commandReceipt struct {
	Fingerprint [32]byte
	Sequences   []uint64
}

func (b *desktopBridge) sendCommands(raw json.RawMessage) (uint64, []uint64, error) {
	if b.replay != nil {
		return 0, nil, errors.New("replays are read-only")
	}
	var batch struct {
		Orders []json.RawMessage `json:"orders"`
	}
	if json.Unmarshal(raw, &batch) != nil || len(batch.Orders) < 1 || len(batch.Orders) > 12 {
		return 0, nil, errors.New("submit 1-12 orders")
	}
	b.nextCommandID++
	id := b.nextCommandID
	body := struct {
		RequestID uint64            `json:"request_id"`
		Orders    []json.RawMessage `json:"orders"`
	}{id, batch.Orders}
	var response struct {
		Queued []uint64 `json:"queued"`
	}
	var err error
	// The same ID and exact order payload are reused after uncertain delivery.
	// Old IDs remain non-executable even after the bounded receipt cache expires.
	for attempt := 0; attempt < 3; attempt++ {
		ctx, cancel := context.WithTimeout(b.ctx, 2*time.Second)
		requestBridge := *b
		requestBridge.ctx = ctx
		err = requestBridge.request("POST", b.server, "/v1/commands", b.matchToken, body, &response)
		cancel()
		if err == nil {
			if b.pendingCommandAcks == nil {
				b.pendingCommandAcks = map[uint64]bool{}
			}
			for _, seq := range response.Queued {
				b.pendingCommandAcks[seq] = true
			}
			return id, response.Queued, nil
		}
		var problem *httpProblem
		if errors.As(err, &problem) && problem.status < 500 && problem.status != http.StatusTooManyRequests {
			return id, nil, err
		}
		if attempt < 2 {
			select {
			case <-b.ctx.Done():
				return id, nil, b.ctx.Err()
			case <-time.After(time.Duration(attempt+1) * 150 * time.Millisecond):
			}
		}
	}
	return id, nil, errors.New("Could not confirm command delivery. Check the unit or production queue before issuing another order.")
}

func (b *desktopBridge) collectCommandAcks(raw json.RawMessage) []orderAck {
	var state struct {
		Acks []orderAck `json:"acks"`
	}
	out := []orderAck{}
	if json.Unmarshal(raw, &state) != nil {
		return out
	}
	for _, ack := range state.Acks {
		b.ackCursor = max(b.ackCursor, ack.Sequence)
		if b.pendingCommandAcks[ack.Sequence] {
			out = append(out, ack)
			delete(b.pendingCommandAcks, ack.Sequence)
		}
	}
	return out
}

// A stalled snapshot request must not block queued input for the general
// account/login HTTP timeout. The client scheduler will fetch another view.
func (b *desktopBridge) pollState() (json.RawMessage, error) {
	ctx, cancel := context.WithTimeout(b.ctx, 2*time.Second)
	defer cancel()
	reader := *b
	reader.ctx = ctx
	var state json.RawMessage
	err := reader.request("GET", b.server, "/v1/state?acks_through="+strconv.FormatUint(b.ackCursor, 10), b.matchToken, nil, &state)
	if err == nil {
		err = b.ensureSelectedMap(state)
	}
	return state, err
}
