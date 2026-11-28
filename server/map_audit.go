package main

// This audit accepts only the data understood by our map loaders. It is not
// malware signature scanning or an OS sandbox; the native loader is a second check.
import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"
)

const mapAuditPolicy = 1

type auditEntity struct{ X, Y, Kind, Owner, Value int }
type auditResources struct{ Gold, Lumber, Oil int }
type auditPlayer struct{ Control, Race, Team, AI int }
type auditLine struct{ X1, Y1, X2, Y2, Owner int }
type auditChunk struct {
	Tag  string
	Data []uint8
}
type auditWarcraft1 struct {
	Present           bool
	Allowed           uint32
	Upgrades          [10][8]uint8
	TrainingTargets   [5]uint16  `json:"training_targets"`
	ProductionPeriods [19]uint16 `json:"production_periods"`
	Routes            []uint16
	RecruitThreshold  uint16 `json:"recruit_threshold"`
	RecruitInterval   uint16 `json:"recruit_interval"`
	RecruitDepartures uint16 `json:"recruit_departures"`
	RecruitLimit      uint16 `json:"recruit_limit"`
}
type auditDocument struct {
	Version            int
	GameID             string `json:"game_id"`
	Name               string
	Era, Width, Height int
	Tiles, Flags       []uint16
	WallOwners         []uint8 `json:"wall_owners"`
	Units              []auditEntity
	Resources          [8]auditResources
	PlayersConfigured  bool `json:"players_configured"`
	Players            [8]auditPlayer
	Roads, Walls       []auditLine
	NativeChunks       []auditChunk `json:"native_chunks"`
	Warcraft1          auditWarcraft1
}

func auditMap(data []byte, game, format string) error {
	if !transferableMap(game, format) {
		return errors.New("unsupported map format or game")
	}
	if len(data) == 0 || len(data) > maxTransferredMap {
		return errors.New("map is empty or exceeds 8 MiB")
	}
	if format == ".pud" {
		return auditPUD(data)
	}
	if !utf8.Valid(data) {
		return errors.New("Arena map must contain valid UTF-8")
	}
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.UseNumber()
	budget := 1500000
	if err := auditJSONValue(dec, reflect.TypeFor[auditDocument](), 0, &budget, ""); err != nil {
		return fmt.Errorf("invalid Arena map: %w", err)
	}
	if _, err := dec.Token(); err != io.EOF {
		return errors.New("map must contain exactly one JSON document")
	}
	var d auditDocument
	if err := json.Unmarshal(data, &d); err != nil {
		return errors.New("invalid Arena map encoding")
	}
	if d.Version != 1 || d.GameID != game {
		return errors.New("wrong game or map version")
	}
	if len(d.Name) > 120 || strings.ContainsFunc(d.Name, unicode.IsControl) {
		return errors.New("invalid map name")
	}
	if d.Width < 16 || d.Height < 16 || d.Width > 256 || d.Height > 256 {
		return errors.New("invalid map dimensions")
	}
	if game == gameWarcraft1 && (d.Width != d.Height || d.Width != 32 && d.Width != 64 && d.Width != 96 && d.Width != 128) {
		return errors.New("invalid Warcraft I map dimensions")
	}
	if d.Era < 0 || d.Era >= 4 || game == gameWarcraft1 && d.Era >= 3 {
		return errors.New("invalid tileset")
	}
	cells := d.Width * d.Height
	if len(d.Tiles) != cells || len(d.Flags) != cells || len(d.WallOwners) != 0 && len(d.WallOwners) != cells {
		return errors.New("incomplete terrain or wall ownership")
	}
	for _, v := range d.WallOwners {
		if v >= 8 {
			return errors.New("invalid wall owner")
		}
	}
	limit, kinds, owners := 10000, 127, 16
	if game == gameWarcraft1 {
		limit, kinds, owners = 200, 56, 5
	}
	if len(d.Units) > limit {
		return errors.New("too many map objects")
	}
	for _, e := range d.Units {
		if e.X < 0 || e.Y < 0 || e.X >= d.Width || e.Y >= d.Height || e.Kind < 0 || e.Kind >= kinds || e.Owner < 0 || e.Owner >= owners || e.Value < 0 || e.Value > 65535 {
			return errors.New("invalid map object")
		}
	}
	for _, r := range d.Resources {
		if r.Gold < 0 || r.Lumber < 0 || r.Oil < 0 || r.Gold > 1000000 || r.Lumber > 1000000 || r.Oil > 1000000 {
			return errors.New("invalid starting resources")
		}
	}
	for _, p := range d.Players {
		if p.Control < 0 || p.Control > 3 || p.Race < 0 || p.Race > 1 || p.Team < 0 || p.Team > 7 || p.AI < 0 || p.AI > 255 {
			return errors.New("invalid player settings")
		}
	}
	for _, lines := range [][]auditLine{d.Roads, d.Walls} {
		if len(lines) > 4096 {
			return errors.New("too many road or wall segments")
		}
		for _, l := range lines {
			if game != gameWarcraft1 || l.X1 < 0 || l.X2 < 0 || l.Y1 < 0 || l.Y2 < 0 || l.X1 >= d.Width || l.X2 >= d.Width || l.Y1 >= d.Height || l.Y2 >= d.Height || l.Owner < 0 || l.Owner >= 5 {
				return errors.New("invalid road or wall segment")
			}
		}
	}
	if len(d.NativeChunks) > 128 || game != gameWarcraft2 && len(d.NativeChunks) > 0 {
		return errors.New("invalid native map sections")
	}
	sections := map[string][]byte{}
	total := 0
	// Preserved terrain sections can predate an editor resize. Validate them
	// against the preserved DIM, not the newly authored top-level dimensions.
	nativeW, nativeH := d.Width, d.Height
	for _, c := range d.NativeChunks {
		if c.Tag == "DIM " && len(c.Data) == 4 {
			nativeW = int(binary.LittleEndian.Uint16(c.Data))
			nativeH = int(binary.LittleEndian.Uint16(c.Data[2:]))
		}
	}
	if nativeW < 16 || nativeH < 16 || nativeW > 256 || nativeH > 256 {
		return errors.New("invalid preserved map dimensions")
	}
	for _, c := range d.NativeChunks {
		if _, ok := sections[c.Tag]; ok {
			return errors.New("duplicate native map section")
		}
		total += len(c.Data)
		if total > 4<<20 {
			return errors.New("native map data exceeds 4 MiB")
		}
		if err := auditPUDSection(c.Tag, c.Data, nativeW, nativeH); err != nil {
			return err
		}
		sections[c.Tag] = c.Data
	}
	if len(d.Warcraft1.Routes) > 65536 || d.Warcraft1.Present && game != gameWarcraft1 {
		return errors.New("invalid Warcraft I scenario settings")
	}
	for _, levels := range d.Warcraft1.Upgrades {
		for _, level := range levels {
			if level > 2 {
				return errors.New("invalid Warcraft I upgrade level")
			}
		}
	}
	return nil
}

// Walk the exact schema before allocating decoded arrays. Reject duplicate and
// case-variant keys (encoding/json alone accepts both), null scalars, floats,
// excess fixed-array items and base64 strings masquerading as byte arrays.
func auditJSONValue(d *json.Decoder, t reflect.Type, depth int, budget *int, field string) error {
	*budget--
	if *budget < 0 || depth > 12 {
		return errors.New("map JSON is too complex")
	}
	tok, err := d.Token()
	if err != nil {
		return errors.New("malformed JSON")
	}
	if tok == nil {
		if t.Kind() == reflect.Slice {
			return nil
		}
		return errors.New("null map value")
	}
	switch t.Kind() {
	case reflect.Struct:
		if tok != json.Delim('{') {
			return errors.New("expected map object")
		}
		fields := map[string]reflect.Type{}
		for i := 0; i < t.NumField(); i++ {
			f := t.Field(i)
			name := f.Tag.Get("json")
			if name == "" {
				name = strings.ToLower(f.Name)
			}
			fields[name] = f.Type
		}
		seen := map[string]bool{}
		for d.More() {
			key, e := d.Token()
			if e != nil {
				return errors.New("malformed field")
			}
			name, ok := key.(string)
			if !ok {
				return errors.New("invalid field")
			}
			ft, ok := fields[name]
			if !ok || seen[name] {
				return errors.New("unknown or duplicate map field")
			}
			seen[name] = true
			if e = auditJSONValue(d, ft, depth+1, budget, name); e != nil {
				return e
			}
		}
		end, e := d.Token()
		if e != nil || end != json.Delim('}') {
			return errors.New("incomplete map object")
		}
	case reflect.Array, reflect.Slice:
		if tok != json.Delim('[') {
			return errors.New("expected map array")
		}
		max := 65536
		switch field {
		case "units":
			max = 10000
		case "roads", "walls":
			max = 4096
		case "native_chunks":
			max = 128
		case "data":
			max = 4 << 20
		}
		if t.Kind() == reflect.Array {
			max = t.Len()
		}
		n := 0
		for d.More() {
			n++
			if n > max {
				return errors.New("map array exceeds limit")
			}
			if e := auditJSONValue(d, t.Elem(), depth+1, budget, ""); e != nil {
				return e
			}
		}
		end, e := d.Token()
		if e != nil || end != json.Delim(']') || t.Kind() == reflect.Array && n != t.Len() {
			return errors.New("invalid map array length")
		}
	case reflect.String:
		s, ok := tok.(string)
		if !ok || len(s) > 120 {
			return errors.New("invalid map string")
		}
		// Unpaired UTF-16 surrogate escapes are replaced by encoding/json but can
		// differ across native decoders. Reject the replacement rune conservatively.
		if strings.ContainsRune(s, utf8.RuneError) {
			return errors.New("invalid map text")
		}
	case reflect.Bool:
		if _, ok := tok.(bool); !ok {
			return errors.New("invalid map boolean")
		}
	case reflect.Int:
		n, ok := tok.(json.Number)
		if !ok {
			return errors.New("invalid map number")
		}
		v, e := strconv.ParseInt(string(n), 10, 32)
		if e != nil || v < 0 {
			return errors.New("invalid map integer")
		}
	case reflect.Uint8, reflect.Uint16, reflect.Uint32:
		n, ok := tok.(json.Number)
		if !ok {
			return errors.New("invalid map number")
		}
		if _, e := strconv.ParseUint(string(n), 10, t.Bits()); e != nil {
			return errors.New("map integer out of range")
		}
	default:
		return errors.New("unsupported map schema type")
	}
	return nil
}

func auditPUD(data []byte) error {
	if len(data) > 4<<20 {
		return errors.New("PUD exceeds 4 MiB")
	}
	sections := map[string][]byte{}
	for at := 0; at < len(data); {
		if len(data)-at < 8 {
			return errors.New("truncated PUD section header")
		}
		tag := string(data[at : at+4])
		size := uint64(binary.LittleEndian.Uint32(data[at+4:]))
		at += 8
		if size > uint64(len(data)-at) {
			return errors.New("truncated PUD section")
		}
		if _, ok := sections[tag]; ok || len(sections) >= 128 {
			return errors.New("duplicate or excessive PUD sections")
		}
		sections[tag] = data[at : at+int(size)]
		at += int(size)
	}
	dim := sections["DIM "]
	if len(dim) != 4 {
		return errors.New("missing PUD dimensions")
	}
	w, h := int(binary.LittleEndian.Uint16(dim)), int(binary.LittleEndian.Uint16(dim[2:]))
	if w < 16 || h < 16 || w > 256 || h > 256 {
		return errors.New("invalid PUD dimensions")
	}
	for tag, data := range sections {
		if err := auditPUDSection(tag, data, w, h); err != nil {
			return err
		}
	}
	for _, tag := range []string{"TYPE", "VER ", "DIM ", "ERA ", "MTXM", "SQM ", "OILM", "REGM", "OWNR", "SIDE", "SGLD", "SLBR", "SOIL", "UNIT"} {
		if _, ok := sections[tag]; !ok {
			return fmt.Errorf("missing PUD section %q", tag)
		}
	}
	return nil
}

func auditPUDSection(tag string, data []byte, w, h int) error {
	n := len(data)
	valid := false
	switch tag {
	case "TYPE":
		valid = n == 16 && string(data[:8]) == "WAR2 MAP" && data[8] == 0
	case "VER ":
		valid = n == 2 && (binary.LittleEndian.Uint16(data) == 0x11 || binary.LittleEndian.Uint16(data) == 0x13)
	case "DIM ":
		valid = n == 4 && int(binary.LittleEndian.Uint16(data)) == w && int(binary.LittleEndian.Uint16(data[2:])) == h
	case "ERA ", "ERAX":
		valid = n == 2 && binary.LittleEndian.Uint16(data) < 4
	case "DESC":
		valid = n == 32
	case "SIGN":
		valid = n == 4
	case "OWNR", "SIDE", "AIPL":
		valid = n == 16
	case "SGLD", "SLBR", "SOIL":
		valid = n == 32
	case "MTXM", "SQM ", "REGM":
		valid = n == 2*w*h
	case "OILM":
		valid = n == w*h
	case "ALOW":
		valid = n == 384
	case "UDTA", "UGRD":
		expected := 5696
		if tag == "UGRD" {
			expected = 782
		}
		// Some original maps carry the extended, ignored UDTA tail. Retain it
		// only with default rules; the game rejects extended custom-rule records.
		valid = n == expected || tag == "UDTA" && n == 5950 && binary.LittleEndian.Uint16(data) != 0
	case "UNIT":
		valid = n%8 == 0 && n/8 <= 10000
		if valid {
			for at := 0; at < n; at += 8 {
				if int(binary.LittleEndian.Uint16(data[at:])) >= w || int(binary.LittleEndian.Uint16(data[at+2:])) >= h || data[at+4] >= 127 || data[at+5] >= 16 {
					valid = false
					break
				}
			}
		}
	default:
		return fmt.Errorf("unsupported native map section %q", tag)
	}
	if !valid {
		return fmt.Errorf("invalid native map section %q", tag)
	}
	return nil
}

// Offline operator audit: use the identical policy as the network path,
// without starting the native parser or contacting any server.
func runMapAudit(args []string) error {
	f := flag.NewFlagSet("audit-map", flag.ContinueOnError)
	game := f.String("game", gameWarcraft2, "warcraft1 or warcraft2")
	path := f.String("map", "", "map file to audit")
	if err := f.Parse(args); err != nil {
		return err
	}
	if *path == "" || f.NArg() != 0 {
		return errors.New("usage: audit-map -game warcraft1|warcraft2 -map <file>")
	}
	file, err := os.Open(*path)
	if err != nil {
		return err
	}
	defer file.Close()
	data, err := io.ReadAll(io.LimitReader(file, maxTransferredMap+1))
	if err != nil {
		return err
	}
	if err = auditMap(data, *game, strings.ToLower(filepath.Ext(*path))); err != nil {
		return err
	}
	return json.NewEncoder(os.Stdout).Encode(map[string]any{"audit_policy": mapAuditPolicy, "sha256": hashText(string(data)), "bytes": len(data), "structural_audit": "passed", "native_loader_checked": false})
}
