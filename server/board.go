package main

// The leaderboards: the best laps per track and class, each with its
// recorded drive. No network here; server.go moves the parts.

import (
	"bytes"
	"compress/zlib"
	"crypto/sha256"
	_ "embed"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"math"
	"math/rand"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
	"unicode"
)

const (
	MaxEntries   = 100
	BoardShown   = 10 // entries in one BOARD list
	KeySize      = 16
	HashSize     = 16
	MaxDriveRaw  = 1 << 20 // bytes of an unpacked drive (about 16 minutes)
	GateRadius   = 40.0    // m beside a gate (seen from above) that still count as through it
	StartRadius  = 150.0   // m from the line where a lap may begin (a field starts behind it)
	MaxStateGap  = 0.25    // s between two states
	MoveSlack    = 4.0     // m more than the speed explains (as in the game: LapDrive.JUMP)
	MaxCraneMove = 300.0   // m the crane may carry a car back to the road
	stateHeld    = 3       // race state "craned"
)

// boardTrack is a track with lists: its layout hash, its length and gates
// [x, z] along the lap, the last one on the start line. tracks.json is
// written by tools/board_tracks.gd.
type boardTrack struct {
	ID     string       `json:"id"`
	Hash   string       `json:"hash"`
	Length float64      `json:"length"`
	Gates  [][2]float64 `json:"gates"`
}

//go:embed tracks.json
var tracksJSON []byte

type Entry struct {
	ID       uint32 `json:"id"`
	Player   string `json:"player"` // SHA-256 of the player's key
	Name     string `json:"name"`
	Ms       uint32 `json:"ms"`
	NoAssist bool   `json:"no_assist,omitempty"`
	Date     string `json:"date"`
}

type Board struct {
	Track   *boardTrack `json:"-"`
	Super   bool        `json:"-"`
	Hash    string      `json:"hash"`
	Entries []Entry     `json:"entries"`
}

type Boards struct {
	dir    string // "": kept in memory only
	rng    *rand.Rand
	list   map[string]*Board
	drives map[uint32][]byte // only without a directory
}

func boardName(track string, super bool) string {
	if super {
		return track + ".super"
	}
	return track + ".std"
}

// NewBoards loads the lists from dir. A list of another layout of its track
// starts anew; drives nobody refers to are removed.
func NewBoards(dir string, seed int64) (*Boards, error) {
	b := &Boards{dir: dir, rng: rand.New(rand.NewSource(seed)), list: map[string]*Board{}, drives: map[uint32][]byte{}}
	var tracks []*boardTrack
	if err := json.Unmarshal(tracksJSON, &tracks); err != nil {
		return nil, err
	}
	if dir != "" {
		if err := os.MkdirAll(filepath.Join(dir, "drives"), 0o755); err != nil {
			return nil, err
		}
	}
	used := map[string]bool{}
	for _, t := range tracks {
		for _, super := range []bool{false, true} {
			bd := &Board{Track: t, Super: super, Hash: t.Hash}
			name := boardName(t.ID, super)
			b.list[name] = bd
			if dir == "" {
				continue
			}
			data, err := os.ReadFile(filepath.Join(dir, name+".json"))
			if errors.Is(err, os.ErrNotExist) {
				continue
			}
			if err != nil {
				return nil, err
			}
			old := Board{}
			if err := json.Unmarshal(data, &old); err != nil {
				// not to be overwritten by an empty list
				return nil, fmt.Errorf("%s.json: %w", name, err)
			}
			if old.Hash != t.Hash {
				log.Printf("board %s: the track has changed, the list starts anew", name)
				continue
			}
			bd.Entries = old.Entries
			for _, e := range bd.Entries {
				used[driveFile(e.ID)] = true
			}
		}
	}
	if dir != "" {
		files, err := os.ReadDir(filepath.Join(dir, "drives"))
		if err != nil {
			return nil, err
		}
		for _, f := range files {
			if !used[f.Name()] {
				os.Remove(filepath.Join(dir, "drives", f.Name()))
			}
		}
	}
	return b, nil
}

func driveFile(id uint32) string { return fmt.Sprintf("%08x.bin", id) }

// Get returns the list, nil if there is none for this layout of the track.
func (b *Boards) Get(track string, super bool, hash []byte) *Board {
	bd := b.list[boardName(track, super)]
	if bd == nil || bd.Hash != hex.EncodeToString(hash) {
		return nil
	}
	return bd
}

func playerOf(key []byte) string {
	if len(bytes.Trim(key, "\x00")) == 0 {
		return "" // nobody
	}
	h := sha256.Sum256(key)
	return hex.EncodeToString(h[:])
}

// Own returns the place (from 1) and the entry of a player, 0 if it has none.
func (bd *Board) Own(player string) (int, *Entry) {
	if player != "" {
		for i := range bd.Entries {
			if bd.Entries[i].Player == player {
				return i + 1, &bd.Entries[i]
			}
		}
	}
	return 0, nil
}

// Wants tells whether a lap would get onto the list.
func (bd *Board) Wants(player string, ms uint32) bool {
	if player == "" || ms == 0 {
		return false
	}
	if _, e := bd.Own(player); e != nil {
		return ms < e.Ms
	}
	return len(bd.Entries) < MaxEntries || ms < bd.Entries[len(bd.Entries)-1].Ms
}

// Add puts a checked lap onto the list; returns its place, 0 if it is not
// good enough any more.
func (b *Boards) Add(bd *Board, player, name string, ms uint32, noAssist bool, drive []byte, now time.Time) (int, error) {
	if !bd.Wants(player, ms) {
		return 0, nil
	}
	e := Entry{Player: player, Name: cleanName(name), Ms: ms, NoAssist: noAssist, Date: now.UTC().Format("2006-01-02")}
	for e.ID == 0 || b.taken(e.ID) {
		e.ID = b.rng.Uint32()
	}
	if err := b.writeDrive(e.ID, drive); err != nil {
		return 0, err
	}
	old := bd.Entries
	var list []Entry
	var gone []uint32
	for _, o := range old {
		if o.Player == player {
			gone = append(gone, o.ID)
		} else {
			list = append(list, o)
		}
	}
	at := sort.Search(len(list), func(i int) bool { return list[i].Ms > ms })
	list = append(list[:at:at], append([]Entry{e}, list[at:]...)...)
	for len(list) > MaxEntries {
		gone = append(gone, list[len(list)-1].ID)
		list = list[:len(list)-1]
	}
	bd.Entries = list
	if err := b.save(bd); err != nil {
		bd.Entries = old
		b.removeDrive(e.ID)
		return 0, err
	}
	for _, id := range gone {
		b.removeDrive(id)
	}
	return at + 1, nil
}

// Forget removes all laps of a player; returns how many.
func (b *Boards) Forget(player string) (int, error) {
	if player == "" {
		return 0, nil
	}
	n := 0
	for _, bd := range b.list {
		_, e := bd.Own(player)
		if e == nil {
			continue
		}
		id, old := e.ID, bd.Entries
		var list []Entry
		for _, o := range old {
			if o.Player != player {
				list = append(list, o)
			}
		}
		bd.Entries = list
		if err := b.save(bd); err != nil {
			bd.Entries = old
			return n, err
		}
		b.removeDrive(id)
		n++
	}
	return n, nil
}

// Drive returns the packed drive of an entry, nil if it is gone.
func (b *Boards) Drive(bd *Board, id uint32) []byte {
	for _, e := range bd.Entries {
		if e.ID == id {
			if b.dir == "" {
				return b.drives[id]
			}
			data, err := os.ReadFile(filepath.Join(b.dir, "drives", driveFile(id)))
			if err != nil {
				log.Printf("drive %08x: %v", id, err)
				return nil
			}
			return data
		}
	}
	return nil
}

func (b *Boards) taken(id uint32) bool {
	for _, bd := range b.list {
		for _, e := range bd.Entries {
			if e.ID == id {
				return true
			}
		}
	}
	return false
}

// --- files -------------------------------------------------------------------------

// writeFile writes beside and swaps in: never half a file.
func writeFile(path string, data []byte) error {
	if err := os.WriteFile(path+".tmp", data, 0o644); err != nil {
		return err
	}
	return os.Rename(path+".tmp", path)
}

func (b *Boards) save(bd *Board) error {
	if b.dir == "" {
		return nil
	}
	data, err := json.MarshalIndent(bd, "", " ")
	if err != nil {
		return err
	}
	return writeFile(filepath.Join(b.dir, boardName(bd.Track.ID, bd.Super)+".json"), data)
}

func (b *Boards) writeDrive(id uint32, data []byte) error {
	if b.dir == "" {
		b.drives[id] = data
		return nil
	}
	return writeFile(filepath.Join(b.dir, "drives", driveFile(id)), data)
}

func (b *Boards) removeDrive(id uint32) {
	delete(b.drives, id)
	if b.dir != "" {
		os.Remove(filepath.Join(b.dir, "drives", driveFile(id)))
	}
}

// cleanName keeps what the game can show: letters, digits, space, - and _.
func cleanName(name string) string {
	var out []rune
	for _, r := range strings.ToUpper(name) {
		if (unicode.IsLetter(r) && r < 0x180) || (r >= '0' && r <= '9') || r == ' ' || r == '-' || r == '_' {
			out = append(out, r)
		}
	}
	if len(out) > 16 {
		out = out[:16]
	}
	if s := strings.TrimSpace(string(out)); s != "" {
		return s
	}
	return "PLAYER"
}

// --- is it a lap? ------------------------------------------------------------------

// checkDrive tells why a packed drive cannot be a lap of the track in ms.
func checkDrive(t *boardTrack, ms uint32, packed []byte) error {
	z, err := zlib.NewReader(bytes.NewReader(packed))
	if err != nil {
		return err
	}
	raw, err := io.ReadAll(io.LimitReader(z, MaxDriveRaw+1))
	if err != nil {
		return err
	}
	if len(raw) > MaxDriveRaw || len(raw)%StateSize != 0 || len(raw) < 2*StateSize {
		return errors.New("not a drive")
	}
	n := len(raw) / StateSize
	gate := 0
	var a CarState
	for i := 0; i < n; i++ {
		s, err := DecodeState(raw[i*StateSize:])
		if err != nil {
			return err
		}
		if s.Held {
			s.Vel = [3]float64{} // where the crane sets it, not how it moves
		}
		if s.Speed() > MaxSpeed {
			return fmt.Errorf("%.0f m/s at %.2f s", s.Speed(), s.T)
		}
		if i == 0 {
			line := t.Gates[len(t.Gates)-1]
			if s.T > MaxStateGap || math.Hypot(s.Pos[0]-line[0], s.Pos[2]-line[1]) > StartRadius {
				return errors.New("does not begin at the line")
			}
			a = s
			continue
		}
		dt := s.T - a.T
		if dt < 0 || dt > MaxStateGap {
			return fmt.Errorf("a gap of %.2f s at %.2f s", dt, s.T)
		}
		way := math.Sqrt(sq(s.Pos[0]-a.Pos[0]) + sq(s.Pos[1]-a.Pos[1]) + sq(s.Pos[2]-a.Pos[2]))
		most := math.Max(a.Speed(), s.Speed())*dt + MoveSlack
		if s.Held || s.State == stateHeld {
			most = MaxCraneMove
		}
		if way > most {
			return fmt.Errorf("a jump of %.1f m at %.2f s", way, s.T)
		}
		for gate < len(t.Gates) && segmentDist(t.Gates[gate], a.Pos, s.Pos) <= GateRadius {
			gate++
		}
		a = s
	}
	if math.Abs(a.T*1000-float64(ms)) > 50 {
		return fmt.Errorf("takes %.2f s, not %.2f s", a.T, float64(ms)/1000)
	}
	if gate < len(t.Gates) {
		return fmt.Errorf("misses gate %d", gate+1)
	}
	line := t.Gates[len(t.Gates)-1]
	if math.Hypot(a.Pos[0]-line[0], a.Pos[2]-line[1]) > GateRadius {
		return errors.New("does not end at the line")
	}
	return nil
}

func sq(v float64) float64 { return v * v }

// segmentDist is the distance of g from the way a-b, seen from above.
func segmentDist(g [2]float64, a, b [3]float64) float64 {
	dx, dz := b[0]-a[0], b[2]-a[2]
	u := 0.0
	if l := dx*dx + dz*dz; l > 1e-9 {
		u = math.Max(0, math.Min(1, ((g[0]-a[0])*dx+(g[1]-a[2])*dz)/l))
	}
	return math.Hypot(a[0]+u*dx-g[0], a[2]+u*dz-g[1])
}
