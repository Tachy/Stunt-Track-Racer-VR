package main

import (
	"bytes"
	"compress/zlib"
	"encoding/hex"
	"fmt"
	"math"
	"os"
	"path/filepath"
	"testing"
	"time"
)

// lapStates drives from gate to gate at v m/s; returns the states and the time.
func lapStates(t *boardTrack, v float64) ([]CarState, uint32) {
	line := t.Gates[len(t.Gates)-1]
	at, next, now := line, 0, 0.0
	const dt = 1.0 / 30
	var out []CarState
	for {
		s := CarState{T: now, Pos: [3]float64{at[0], 10, at[1]}, Rot: [4]float64{0, 0, 0, 1}, Vel: [3]float64{v, 0, 0}, State: 1}
		out = append(out, s)
		if next == len(t.Gates) {
			return out, uint32(math.Round(now * 1000))
		}
		g := t.Gates[next]
		d := math.Hypot(g[0]-at[0], g[1]-at[1])
		step := math.Min(v*dt, d)
		if d > 0 {
			at = [2]float64{at[0] + (g[0]-at[0])/d*step, at[1] + (g[1]-at[1])/d*step}
		}
		if d <= v*dt {
			next++
		}
		now += dt
	}
}

func packStates(list []CarState) []byte {
	var raw []byte
	for _, s := range list {
		raw = append(raw, EncodeState(s)...)
	}
	var b bytes.Buffer
	z := zlib.NewWriter(&b)
	z.Write(raw)
	z.Close()
	return b.Bytes()
}

func testBoards(t *testing.T, dir string) (*Boards, *Board) {
	b, err := NewBoards(dir, 1)
	if err != nil {
		t.Fatal(err)
	}
	return b, b.list["first_flight.std"]
}

func TestCheckDrive(t *testing.T) {
	_, bd := testBoards(t, "")
	for _, b := range []float64{20, 45} {
		list, ms := lapStates(bd.Track, b)
		if err := checkDrive(bd.Track, ms, packStates(list)); err != nil {
			t.Fatalf("a lap at %.0f m/s: %v", b, err)
		}
	}
	bad := map[string]func(l []CarState) ([]CarState, uint32){
		"another time":   func(l []CarState) ([]CarState, uint32) { return l, 20000 },
		"too fast":       func(l []CarState) ([]CarState, uint32) { l[9].Vel[0] = 160; return l, 0 },
		"a hole":         func(l []CarState) ([]CarState, uint32) { return append(l[:50:50], l[70:]...), 0 },
		"half a lap":     func(l []CarState) ([]CarState, uint32) { return l[:len(l)/2], 0 },
		"the wrong way":  func(l []CarState) ([]CarState, uint32) { return backwards(l), 0 },
		"standing still": func(l []CarState) ([]CarState, uint32) { return still(l), 0 },
		"a shortcut": func(l []CarState) ([]CarState, uint32) {
			for i := range l {
				l[i].Pos[0], l[i].Pos[2] = l[0].Pos[0], l[0].Pos[2]
			}
			return l, 0
		},
		"a jump": func(l []CarState) ([]CarState, uint32) {
			for i := 100; i < len(l); i++ {
				l[i].Pos[1] += 30
			}
			return l, 0
		},
	}
	for what, f := range bad {
		list, ms := lapStates(bd.Track, 45)
		list, claimed := f(list)
		if claimed != 0 {
			ms = claimed
		} else {
			ms = uint32(math.Round(list[len(list)-1].T * 1000))
		}
		if err := checkDrive(bd.Track, ms, packStates(list)); err == nil {
			t.Errorf("%s accepted", what)
		}
	}
	list, ms := lapStates(bd.Track, 45)
	for i := 100; i < len(list); i++ {
		list[i].Pos[1] += 30
	}
	list[100].Held = true
	list[100].Vel = [3]float64{-327, 0, 327} // as older games recorded it
	if err := checkDrive(bd.Track, ms, packStates(list)); err != nil {
		t.Errorf("set down by the crane: %v", err)
	}
	for _, junk := range [][]byte{nil, []byte("no zlib"), packStates(nil), packStates(list)[:500]} {
		if checkDrive(bd.Track, ms, junk) == nil {
			t.Error("junk accepted")
		}
	}
	var bomb bytes.Buffer
	z := zlib.NewWriter(&bomb)
	z.Write(make([]byte, 36*100000))
	z.Close()
	if checkDrive(bd.Track, ms, bomb.Bytes()) == nil {
		t.Error("too big a drive accepted")
	}
}

func backwards(l []CarState) []CarState {
	out := make([]CarState, len(l))
	for i := range l {
		out[i] = l[len(l)-1-i]
		out[i].T = l[i].T
	}
	return out
}

func still(l []CarState) []CarState {
	for i := range l {
		l[i].Pos = l[0].Pos
	}
	return l
}

func TestBoardOrder(t *testing.T) {
	dir := t.TempDir()
	b, bd := testBoards(t, dir)
	now := time.Unix(1000, 0)
	add := func(player string, ms uint32) int {
		at, err := b.Add(bd, player, player, ms, false, []byte(player), now)
		if err != nil {
			t.Fatal(err)
		}
		return at
	}
	if add("a", 50000) != 1 || add("b", 40000) != 1 || add("c", 50000) != 3 {
		t.Fatalf("order: %+v", bd.Entries)
	}
	if add("a", 50000) != 0 || add("a", 60000) != 0 {
		t.Fatal("no better, but taken")
	}
	if add("c", 45000) != 2 || len(bd.Entries) != 3 {
		t.Fatalf("better lap: %+v", bd.Entries)
	}
	for i := 0; i < MaxEntries; i++ {
		add(fmt.Sprintf("p%d", i), uint32(41000+i))
	}
	if len(bd.Entries) != MaxEntries || bd.Wants("new", 90000) || !bd.Wants("new", 30000) {
		t.Fatalf("limit: %d", len(bd.Entries))
	}
	// the files: as many drives as entries, and all is there after a restart
	if f, _ := os.ReadDir(filepath.Join(dir, "drives")); len(f) != MaxEntries {
		t.Fatalf("%d drives", len(f))
	}
	b2, bd2 := testBoards(t, dir)
	if len(bd2.Entries) != MaxEntries || bd2.Entries[0] != bd.Entries[0] || string(b2.Drive(bd2, bd2.Entries[0].ID)) != "b" {
		t.Fatalf("restart: %+v", bd2.Entries[0])
	}
	if n, err := b2.Forget("b"); n != 1 || err != nil || bd2.Entries[0].Player == "b" {
		t.Fatal("not forgotten")
	}
	if _, bd3 := testBoards(t, dir); len(bd3.Entries) != MaxEntries-1 {
		t.Fatal("forgotten only until the restart")
	}
}

func TestBoardFiles(t *testing.T) {
	dir := t.TempDir()
	b, bd := testBoards(t, dir)
	if _, err := b.Add(bd, "a", "A", 50000, false, []byte("x"), time.Unix(1000, 0)); err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(dir, "first_flight.std.json")
	data, _ := os.ReadFile(file)
	// the track has changed: an empty list, its drives go
	os.WriteFile(file, bytes.Replace(data, []byte(bd.Hash), []byte("0123"), 1), 0o644)
	if _, bd2 := testBoards(t, dir); len(bd2.Entries) != 0 {
		t.Fatal("laps of the old layout kept")
	}
	if f, _ := os.ReadDir(filepath.Join(dir, "drives")); len(f) != 0 {
		t.Fatal("drive left over")
	}
	// a broken file is not thrown away
	os.WriteFile(file, data[:40], 0o644)
	if _, err := NewBoards(dir, 1); err == nil {
		t.Fatal("broken list ignored")
	}
}

func TestCleanName(t *testing.T) {
	for in, want := range map[string]string{" jöhn_1 ": "JÖHN_1", "a\x00<b>\n": "AB", "": "PLAYER", "漢字": "PLAYER", "ABCDEFGHIJKLMNOPQRS": "ABCDEFGHIJKLMNOP"} {
		if got := cleanName(in); got != want {
			t.Errorf("%q -> %q", in, got)
		}
	}
}

// over the wire: offer a lap, send the drive, see the list, fetch the drive
func TestRecordFlow(t *testing.T) {
	h := newHarness(t)
	a := h.client("1.1.1.1:5000", "Ann")
	bd := h.sv.Boards.list["first_flight.std"]
	hash, _ := hex.DecodeString(bd.Hash)
	list, ms := lapStates(bd.Track, 45)
	data := packStates(list)
	parts := (len(data) + MaxTrackPart - 1) / MaxTrackPart
	part := func(i int) []byte { return data[i*MaxTrackPart : min((i+1)*MaxTrackPart, len(data))] }
	offer := Event{Kind: EvRecord, Track: "first_flight", Hash: hash, Key: goldenBytes(1), Ms: ms, NoAssist: true, DriveOf: uint16(parts)}
	send := func(c *fakeClient, o Event) *Event {
		h.event(c, o)
		if p := c.last(EvPlace); p.Status != PlaceSend {
			return p
		}
		for i := 0; i < parts; i++ {
			if i%50 == 0 {
				h.now = h.now.Add(time.Second)
			}
			h.event(c, Event{Kind: EvDrive, DrivePart: uint16(i), DriveOf: uint16(parts), Data: part(i)})
		}
		return c.last(EvPlace)
	}
	if p := send(a, offer); p.Status != PlaceOn || p.Place != 1 || p.Count != 1 {
		t.Fatalf("place: %+v", p)
	}
	if p := send(a, offer); p.Status != PlaceSlow || p.Place != 1 {
		t.Fatalf("again: %+v", p)
	}
	b := h.client("2.2.2.2:6000", "Bob")
	faked := offer
	faked.Key, faked.Ms = goldenBytes(9), ms-5000
	if p := send(b, faked); p.Status != PlaceRefused || len(bd.Entries) != 1 {
		t.Fatalf("a wrong time: %+v", p)
	}
	for what, f := range map[string]func(e *Event){
		"another layout": func(e *Event) { e.Hash = goldenBytes(3) },
		"unknown track":  func(e *Event) { e.Track = "../x" },
		"nobody":         func(e *Event) { e.Key = make([]byte, KeySize) },
		"huge":           func(e *Event) { e.DriveOf = MaxDriveParts + 1 },
	} {
		e := offer
		f(&e)
		h.event(b, e)
		if p := b.last(EvPlace); p.Status != PlaceRefused {
			t.Errorf("%s: %+v", what, p)
		}
	}
	// the list, seen by Bob and by Ann
	h.event(b, Event{Kind: EvAskBoard, Track: "first_flight", Hash: hash, Key: make([]byte, KeySize)})
	l := b.last(EvBoard)
	if l == nil || l.Count != 1 || l.Place != 0 || len(l.Lines) != 1 || l.Lines[0].Name != "ANN" || l.Lines[0].Flags != EntryNoAssist {
		t.Fatalf("list: %+v", l)
	}
	h.event(a, Event{Kind: EvAskBoard, Track: "first_flight", Hash: hash, Key: goldenBytes(1)})
	if l := a.last(EvBoard); l.Place != 1 || l.Ms != ms || l.Lines[0].Flags != EntryNoAssist|EntryOwn {
		t.Fatalf("own place: %+v", l)
	}
	// Bob fetches Ann's drive: a few parts at once
	h.event(b, Event{Kind: EvAskDrive, Track: "first_flight", Hash: hash, EntryID: l.Lines[0].ID})
	for i := 0; i < 20; i++ {
		h.sv.Tick(h.now)
	}
	if n := len(h.sv.byAddr[b.addr].out); n > DriveWindow {
		t.Fatalf("%d parts at once", n)
	}
	for i := 0; i < 3*parts; i++ {
		h.now = h.now.Add(20 * time.Millisecond)
		h.sv.Tick(h.now)
		h.send(b, PktAck, nil)
	}
	var got []byte
	for _, e := range b.events {
		if e.Kind == EvDrive {
			got = append(got, e.Data...)
		}
	}
	if !bytes.Equal(got, data) {
		t.Fatalf("drive: %d of %d bytes", len(got), len(data))
	}
	h.event(b, Event{Kind: EvAskDrive, Track: "first_flight", Hash: hash, EntryID: 1})
	if d := b.last(EvDrive); d.DriveOf != 0 {
		t.Fatalf("a drive that is not there: %+v", d)
	}
	h.event(a, Event{Kind: EvForget, Key: goldenBytes(1)})
	if len(bd.Entries) != 0 {
		t.Fatal("not forgotten")
	}
}

func TestRecordInterrupted(t *testing.T) {
	h := newHarness(t)
	a := h.client("1.1.1.1:5000", "Ann")
	bd := h.sv.Boards.list["first_flight.std"]
	hash, _ := hex.DecodeString(bd.Hash)
	offer := Event{Kind: EvRecord, Track: "first_flight", Hash: hash, Key: goldenBytes(1), Ms: 40000, DriveOf: 3}
	h.event(a, offer)
	h.event(a, Event{Kind: EvDrive, DrivePart: 1, DriveOf: 3, Data: []byte("x")})
	if p := a.last(EvPlace); p.Status != PlaceRefused {
		t.Fatalf("part out of line: %+v", p)
	}
	h.event(a, offer)
	s := h.sv.byAddr[a.addr]
	for i := 0; i < 16; i++ {
		h.now = h.now.Add(2 * time.Second)
		h.send(a, PktAck, nil)
		h.sv.Tick(h.now)
	}
	if s.record != nil {
		t.Fatal("unfinished upload kept")
	}
	h.now = h.now.Add(time.Minute)
	for i := 0; i <= RecordsPerMinute; i++ {
		h.event(a, offer)
	}
	if p := a.last(EvPlace); p.Status != PlaceLater {
		t.Fatalf("no limit: %+v", p)
	}
}
