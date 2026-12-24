package main

import (
	"bytes"
	"log"
	"strings"
	"testing"
	"time"
)

// fakeClient plays one game client against the server core.
type fakeClient struct {
	addr   string
	token  uint32
	seq    uint16
	outID  uint16
	inAck  uint16
	events []Event
	states int    // car states received
	slots  []byte // their places, in the last packet
}

type harness struct {
	sv      *Server
	now     time.Time
	clients map[string]*fakeClient
}

func newHarness(t *testing.T) *harness {
	h := &harness{now: time.Unix(1000, 0), clients: map[string]*fakeClient{}}
	h.sv = NewServer(h.now, 1, func(addr string, data []byte) {
		c := h.clients[addr]
		hd, body, err := ParseHeader(data)
		if c == nil || err != nil {
			t.Fatalf("bad packet to %s", addr)
		}
		switch hd.Type {
		case PktWelcome:
			r := Reader{B: body}
			c.token = r.U32()
		case PktEvent:
			e, err := DecodeEvent(body)
			if err != nil {
				t.Fatal(err)
			}
			if e.ID == c.inAck+1 {
				c.inAck = e.ID
				c.events = append(c.events, e)
			}
		case PktState:
			c.slots = nil
			for _, s := range SplitStates(body) {
				c.states++
				c.slots = append(c.slots, s.Slot)
			}
		}
	})
	return h
}

func (h *harness) client(addr, name string) *fakeClient {
	c := &fakeClient{addr: addr}
	h.clients[addr] = c
	h.send(c, PktHello, EncodeHello(Hello{Version: Version, Name: name}))
	if c.token == 0 {
		panic("no welcome")
	}
	return c
}

func (h *harness) send(c *fakeClient, typ byte, payload []byte) {
	c.seq++
	h.sv.Handle(Packet(Header{Type: typ, Seq: c.seq, Ack: c.inAck, Token: c.token}, payload), c.addr, h.now)
}

func (h *harness) event(c *fakeClient, e Event) {
	c.outID++
	e.ID = c.outID
	h.send(c, PktEvent, EncodeEvent(e))
}

// state sends the states of the cars at slots (default: its own, from MATCH).
func (h *harness) state(c *fakeClient, raceS float64, slots ...byte) {
	if len(slots) == 0 {
		slots = []byte{c.last(EvMatch).Slot}
	}
	s := goldenState()
	s.T = raceS
	var list []SlotState
	for _, k := range slots {
		list = append(list, SlotState{Slot: k, Raw: EncodeState(s)})
	}
	h.send(c, PktState, JoinStates(list))
}

func (c *fakeClient) last(kind byte) *Event {
	for i := len(c.events) - 1; i >= 0; i-- {
		if c.events[i].Kind == kind {
			return &c.events[i]
		}
	}
	return nil
}

func startRace(t *testing.T, h *harness) (*fakeClient, *fakeClient) {
	a := h.client("1.1.1.1:5000", "Ann")
	b := h.client("2.2.2.2:6000", "Bob")
	h.event(a, Event{Kind: EvJoin, Mode: JoinCreate, Track: "camel_back"})
	room := a.last(EvRoom)
	if room == nil || len(room.Code) != 4 {
		t.Fatalf("no room: %+v", a.events)
	}
	h.event(b, Event{Kind: EvJoin, Mode: JoinCode, Code: room.Code, Track: "ignored"})
	ma, mb := a.last(EvMatch), b.last(EvMatch)
	if ma == nil || mb == nil || ma.Slot != 0 || mb.Slot != 1 || mb.Track != "camel_back" || ma.HostSlot != 0 || len(ma.Cars) != 2 || ma.Cars[1].Name != "Bob" || mb.Cars[0].Name != "Ann" {
		t.Fatalf("match: %+v / %+v", ma, mb)
	}
	h.event(a, Event{Kind: EvReady})
	if a.last(EvStart) != nil {
		t.Fatal("start before both ready")
	}
	h.event(b, Event{Kind: EvReady})
	sa, sb := a.last(EvStart), b.last(EvStart)
	if sa == nil || sb == nil || sa.DropMs != DropDelayMs || sb.DropMs != sa.DropMs {
		t.Fatalf("start: %+v %+v", sa, sb)
	}
	return a, b
}

func TestRaceFinishOrder(t *testing.T) {
	h := newHarness(t)
	a, b := startRace(t, h)
	h.state(a, 1.0)
	if b.states != 1 {
		t.Fatalf("state not relayed")
	}
	h.state(a, 0.5)
	// an older sequence number is dropped
	a.seq -= 2
	h.state(a, 0.4)
	if b.states != 2 {
		t.Fatalf("stale state relayed: %d", b.states)
	}
	a.seq += 2
	for lap := byte(1); lap <= 3; lap++ {
		h.event(a, Event{Kind: EvLap, Laps: lap, Ms: uint32(lap) * 30000})
		h.event(b, Event{Kind: EvLap, Slot: 1, Laps: lap, Ms: uint32(lap) * 31000})
	}
	if o := b.last(EvOpp); o == nil || o.Slot != 0 || o.What != EvLap || o.Laps != 3 {
		t.Fatalf("lap relay: %+v", o)
	}
	h.event(b, Event{Kind: EvFinish, Slot: 1, Ms: 93000, BestMs: 31000})
	if a.last(EvResult) != nil {
		t.Fatal("result before the order is clear")
	}
	h.event(b, Event{Kind: EvFinish, Slot: 0, Ms: 94000}) // not its car
	h.event(a, Event{Kind: EvFinish, Ms: 90000, BestMs: 30000})
	ra, rb := a.last(EvResult), b.last(EvResult)
	if ra == nil || rb == nil || ra.Settled != 2 || !bytes.Equal(ra.Order, []byte{0, 1}) || !bytes.Equal(rb.Order, ra.Order) {
		t.Fatalf("result: %+v %+v", ra, rb)
	}
}

func TestFinisherWinsWhenOtherClockPasses(t *testing.T) {
	h := newHarness(t)
	a, b := startRace(t, h)
	h.event(a, Event{Kind: EvLap, Laps: 1, Ms: 30000})
	h.event(a, Event{Kind: EvFinish, Ms: 90000})
	h.state(b, 90.2)
	if a.last(EvResult) != nil {
		t.Fatal("decided inside the slack")
	}
	h.state(b, 90.6)
	if r := a.last(EvResult); r == nil || r.Settled != 1 || r.Order[0] != 0 {
		t.Fatalf("result: %+v", r)
	}
}

func TestWreckAndTimeout(t *testing.T) {
	h := newHarness(t)
	a, b := startRace(t, h)
	h.event(a, Event{Kind: EvWrecked})
	if o := b.last(EvOpp); o == nil || o.What != EvWrecked {
		t.Fatalf("wreck relay: %+v", o)
	}
	if b.last(EvResult) != nil {
		t.Fatal("a wrecked car alone decides nothing: the other must finish")
	}
	// b goes silent: both out -> no winner (a still gets it)
	for i := 0; i < 3; i++ {
		h.now = h.now.Add(2 * time.Second)
		h.send(a, PktAck, nil)
		h.sv.Tick(h.now)
	}
	if r := a.last(EvResult); r == nil || r.Settled != 2 {
		t.Fatalf("result: %+v", r)
	}
	if len(h.sv.sessions) != 1 {
		t.Fatalf("silent session kept: %d", len(h.sv.sessions))
	}
}

func TestResendUntilAcked(t *testing.T) {
	h := newHarness(t)
	a := h.client("1.1.1.1:5000", "Ann")
	h.event(a, Event{Kind: EvJoin, Mode: JoinQuick, Track: "first_flight"})
	if len(h.sv.byAddr[a.addr].out) != 1 {
		t.Fatal("ROOM not queued")
	}
	h.now = h.now.Add(150 * time.Millisecond)
	h.sv.Tick(h.now)
	h.send(a, PktAck, nil) // a.inAck = 1 now
	if n := len(h.sv.byAddr[a.addr].out); n != 0 {
		t.Fatalf("acked event still queued: %d", n)
	}
	// quick match pairs the next player
	b := h.client("2.2.2.2:6000", "Bob")
	h.event(b, Event{Kind: EvJoin, Mode: JoinQuick, Track: "other"})
	if m := b.last(EvMatch); m == nil || m.Track != "first_flight" {
		t.Fatalf("quick match: %+v", m)
	}
}

func TestJoinErrors(t *testing.T) {
	h := newHarness(t)
	startRace(t, h)
	c := h.client("3.3.3.3:7000", "Cat")
	h.event(c, Event{Kind: EvJoin, Mode: JoinCode, Code: "ZZZZ"})
	if e := c.last(EvError); e == nil || e.ErrNo != ErrRoomNotFound {
		t.Fatalf("not found: %+v", e)
	}
	var code string
	for k := range h.sv.rooms {
		code = k
	}
	h.event(c, Event{Kind: EvJoin, Mode: JoinCode, Code: code})
	if e := c.last(EvError); e == nil || e.ErrNo != ErrRoomFull {
		t.Fatalf("full: %+v", c.events)
	}
}

// The log tells who joined which room, who left it and who was refused.
func TestJoinsLogged(t *testing.T) {
	var out bytes.Buffer
	old := log.Writer()
	log.SetOutput(&out)
	defer log.SetOutput(old)
	h := newHarness(t)
	h.sv.Verbose = true
	a := h.client("1.1.1.1:5000", "Ann")
	b := h.client("2.2.2.2:6000", "Bob")
	c := h.client("3.3.3.3:7000", "Cat")
	d := h.client("4.4.4.4:8000", "Dan")
	expect := func(line string) {
		t.Helper()
		if !strings.Contains(out.String(), line+"\n") {
			t.Fatalf("%q is not in the log:\n%s", line, out.String())
		}
		out.Reset()
	}
	h.event(c, Event{Kind: EvJoin, Mode: JoinCode, Code: "ZZZZ"})
	expect(`room "ZZZZ": "Cat" refused (no such room)`)
	h.event(c, Event{Kind: EvTake, OfferID: 99})
	expect(`offer 99: "Cat" refused (gone or its own)`)

	h.event(a, Event{Kind: EvOffer, Track: "camel_back", Size: 3})
	r := h.sv.byAddr[a.addr].room
	h.event(b, Event{Kind: EvTake, OfferID: r.OfferID})
	expect("room " + r.Code + `: "Bob" joined (2 of 3)`)
	h.event(c, Event{Kind: EvJoin, Mode: JoinCode, Code: r.Code})
	expect("room " + r.Code + `: "Cat" joined (3 of 3)`)
	h.event(d, Event{Kind: EvTake, OfferID: r.OfferID})
	expect("room " + r.Code + `: "Dan" refused (full)`)
	h.event(d, Event{Kind: EvJoin, Mode: JoinCode, Code: r.Code})
	expect("room " + r.Code + `: "Dan" refused (full or started)`)
	h.event(c, Event{Kind: EvLeave})
	expect("room " + r.Code + `: "Cat" left (2 of 3)`)
	h.event(a, Event{Kind: EvLeave})
	expect("room " + r.Code + `: "Bob" sent out (the host gave up)`)
}

func lobbyTick(h *harness) {
	h.now = h.now.Add(LobbyInterval)
	h.sv.Tick(h.now)
}

func TestLobbyOfferTake(t *testing.T) {
	h := newHarness(t)
	a := h.client("1.1.1.1:5000", "Ann")
	b := h.client("2.2.2.2:6000", "Bob")
	h.event(b, Event{Kind: EvWatch, On: true})
	if l := b.last(EvLobby); l == nil || l.Online != 2 || len(l.Offers) != 0 {
		t.Fatalf("first lobby: %+v", l)
	}
	h.event(a, Event{Kind: EvOffer, Track: "camel_back", Rules: RuleSuper | RuleNoPitchAssist})
	lobbyTick(h)
	l := b.last(EvLobby)
	if l == nil || len(l.Offers) != 1 || l.Offers[0].Name != "Ann" || l.Offers[0].Track != "camel_back" || l.Offers[0].Rules != RuleSuper|RuleNoPitchAssist {
		t.Fatalf("offer not listed: %+v", l)
	}
	if a.last(EvLobby) != nil {
		t.Fatal("lobby sent to a non-watcher")
	}
	h.event(a, Event{Kind: EvWatch, On: true})
	if l := a.last(EvLobby); l == nil || len(l.Offers) != 0 {
		t.Fatalf("own offer listed: %+v", l)
	}
	// own offer: not to be taken
	h.event(a, Event{Kind: EvTake, OfferID: l.Offers[0].ID})
	if e := a.last(EvError); e == nil || e.ErrNo != ErrOfferGone {
		t.Fatalf("own offer taken: %+v", a.events)
	}
	h.event(b, Event{Kind: EvTake, OfferID: l.Offers[0].ID})
	ma, mb := a.last(EvMatch), b.last(EvMatch)
	if ma == nil || mb == nil || ma.Slot != 0 || mb.Slot != 1 || mb.Track != "camel_back" || mb.Rules != RuleSuper|RuleNoPitchAssist || mb.Cars[0].Name != "Ann" {
		t.Fatalf("match: %+v / %+v", ma, mb)
	}
	lobbyTick(h)
	if l := b.last(EvLobby); len(l.Offers) != 0 {
		t.Fatalf("taken offer still listed: %+v", l)
	}
	// a third one comes too late
	c := h.client("3.3.3.3:7000", "Cat")
	h.event(c, Event{Kind: EvTake, OfferID: l.Offers[0].ID})
	if e := c.last(EvError); e == nil || e.ErrNo != ErrOfferGone {
		t.Fatalf("late take: %+v", c.events)
	}
}

func TestLobbyOfferGone(t *testing.T) {
	h := newHarness(t)
	a := h.client("1.1.1.1:5000", "Ann")
	b := h.client("2.2.2.2:6000", "Bob")
	h.event(b, Event{Kind: EvWatch, On: true})
	h.event(a, Event{Kind: EvOffer, Track: "camel_back"})
	h.event(a, Event{Kind: EvOffer, Track: "big_dipper"}) // replaces the first
	lobbyTick(h)
	if l := b.last(EvLobby); len(l.Offers) != 1 || l.Offers[0].Track != "big_dipper" {
		t.Fatalf("replaced offer: %+v", l)
	}
	h.event(a, Event{Kind: EvLeave})
	lobbyTick(h)
	if l := b.last(EvLobby); len(l.Offers) != 0 {
		t.Fatalf("withdrawn offer listed: %+v", l)
	}
	// an offer of a player gone silent disappears too
	h.event(a, Event{Kind: EvOffer, Track: "camel_back"})
	for i := 0; i < 3; i++ {
		h.now = h.now.Add(2 * time.Second)
		h.send(b, PktAck, nil)
		h.sv.Tick(h.now)
	}
	if l := b.last(EvLobby); len(l.Offers) != 0 || l.Online != 1 {
		t.Fatalf("offer of a silent player: %+v", l)
	}
	// b offers while watching, then takes a newer offer of c instead
	h.event(b, Event{Kind: EvOffer, Track: "little_ramp"})
	c := h.client("3.3.3.3:7000", "Cat")
	h.event(c, Event{Kind: EvOffer, Track: "big_dipper"})
	lobbyTick(h)
	l := b.last(EvLobby)
	if len(l.Offers) != 1 || l.Offers[0].Name != "Cat" {
		t.Fatalf("own offer listed: %+v", l)
	}
	d := h.client("4.4.4.4:8000", "Dan")
	h.event(d, Event{Kind: EvWatch, On: true})
	if l := d.last(EvLobby); len(l.Offers) != 2 || l.Offers[0].Name != "Bob" || l.Offers[1].Name != "Cat" {
		t.Fatalf("order: %+v", l)
	}
	h.event(b, Event{Kind: EvTake, OfferID: l.Offers[0].ID})
	if m := b.last(EvMatch); m == nil || m.Track != "big_dipper" {
		t.Fatalf("take while offering: %+v", m)
	}
	lobbyTick(h)
	if l := b.last(EvLobby); len(l.Offers) != 0 {
		t.Fatalf("both offers should be gone: %+v", l)
	}
}

// A shared track goes with the offer to the one who takes it, before MATCH.
func TestSharedTrack(t *testing.T) {
	h := newHarness(t)
	a := h.client("1.1.1.1:5000", "Ann")
	b := h.client("2.2.2.2:6000", "Bob")
	parts := [][]byte{[]byte("first part"), []byte("second")}
	for i, p := range parts {
		h.event(a, Event{Kind: EvTrack, Part: byte(i), Parts: 2, Data: p})
	}
	h.event(a, Event{Kind: EvOffer, Track: "custom/my_track"})
	h.event(b, Event{Kind: EvWatch, On: true})
	l := b.last(EvLobby)
	if l == nil || len(l.Offers) != 1 || l.Offers[0].Track != "custom/my_track" {
		t.Fatalf("offer: %+v", l)
	}
	h.event(b, Event{Kind: EvTake, OfferID: l.Offers[0].ID})
	var got [][]byte
	matched := false
	for _, e := range b.events {
		switch e.Kind {
		case EvTrack:
			if matched || int(e.Part) != len(got) || e.Parts != 2 {
				t.Fatalf("track part out of order: %+v", e)
			}
			got = append(got, e.Data)
		case EvMatch:
			matched = true
		}
	}
	if !matched || len(got) != 2 || string(got[0]) != "first part" || string(got[1]) != "second" {
		t.Fatalf("shared track: %q matched=%v", got, matched)
	}
	for _, e := range a.events {
		if e.Kind == EvTrack {
			t.Fatal("track sent back to its owner")
		}
	}
	// the upload went with that offer: a new offer without TRACK has none
	c := h.client("3.3.3.3:7000", "Cat")
	h.event(a, Event{Kind: EvLeave})
	h.event(a, Event{Kind: EvOffer, Track: "camel_back"})
	lobbyTick(h)
	h.event(c, Event{Kind: EvWatch, On: true})
	h.event(c, Event{Kind: EvTake, OfferID: c.last(EvLobby).Offers[0].ID})
	if c.last(EvTrack) != nil || c.last(EvMatch) == nil {
		t.Fatalf("built-in track: %+v", c.events)
	}
}

// Incomplete or oversized uploads are dropped.
func TestSharedTrackRejected(t *testing.T) {
	h := newHarness(t)
	a := h.client("1.1.1.1:5000", "Ann")
	b := h.client("2.2.2.2:6000", "Bob")
	h.event(a, Event{Kind: EvTrack, Part: 0, Parts: 2, Data: []byte("only one")})
	h.event(a, Event{Kind: EvOffer, Track: "custom/x"})
	h.event(b, Event{Kind: EvWatch, On: true})
	h.event(b, Event{Kind: EvTake, OfferID: b.last(EvLobby).Offers[0].ID})
	if b.last(EvTrack) != nil || b.last(EvMatch) == nil {
		t.Fatalf("incomplete upload sent: %+v", b.events)
	}
	s := h.sv.sessions[a.token]
	h.event(a, Event{Kind: EvTrack, Part: 0, Parts: 1, Data: make([]byte, MaxTrackPart+1)})
	if s.upload != nil {
		t.Fatal("oversized part kept")
	}
	h.event(a, Event{Kind: EvTrack, Part: 0, Parts: MaxTrackParts + 1, Data: []byte("x")})
	if s.upload != nil {
		t.Fatal("too many parts kept")
	}
}

// field opens a race of size cars by the first of n players; the others join.
func field(t *testing.T, h *harness, n int, size byte, fill bool) []*fakeClient {
	var cs []*fakeClient
	for i := 0; i < n; i++ {
		cs = append(cs, h.client(string(rune('1'+i))+".1.1.1:5000", string(rune('A'+i))))
	}
	h.event(cs[0], Event{Kind: EvOffer, Track: "camel_back", Size: size, Fill: fill})
	for i, c := range cs[1:] {
		h.event(c, Event{Kind: EvWatch, On: true})
		o := c.last(EvLobby).Offers[0]
		if int(o.Players) != i+1 || o.Size != size || o.Fill != fill {
			t.Fatalf("offer: %+v", o)
		}
		h.event(c, Event{Kind: EvTake, OfferID: o.ID})
	}
	for i, c := range cs {
		r := c.last(EvRoom)
		if r == nil || len(r.Cars) != n || r.Host != (i == 0) || r.Track != "camel_back" {
			t.Fatalf("room of %d: %+v", i, r)
		}
		if c.last(EvMatch) != nil {
			t.Fatal("started without the host")
		}
	}
	return cs
}

func lineUp(t *testing.T, h *harness, cs []*fakeClient, drivers []byte) {
	h.event(cs[0], Event{Kind: EvGo, Drivers: drivers})
	for _, c := range cs {
		if c.last(EvMatch) == nil {
			t.Fatal("no match")
		}
		h.event(c, Event{Kind: EvReady})
	}
	if cs[0].last(EvStart) == nil {
		t.Fatal("no start")
	}
}

func TestFieldLineUp(t *testing.T) {
	h := newHarness(t)
	cs := field(t, h, 3, 9, true)
	h.event(cs[1], Event{Kind: EvGo}) // not the host
	if cs[0].last(EvMatch) != nil {
		t.Fatal("started by a guest")
	}
	lineUp(t, h, cs, []byte{9, 8, 7, 6, 5, 4, 3, 2}) // two more than fit
	seen := map[byte]bool{}
	for i, c := range cs {
		m := c.last(EvMatch)
		if len(m.Cars) != 9 || m.Slot < 6 || seen[m.Slot] || m.Cars[m.Slot].Name != string(rune('A'+i)) || m.HostSlot != cs[0].last(EvMatch).Slot {
			t.Fatalf("match: %+v", m)
		}
		seen[m.Slot] = true
		for k := 0; k < 6; k++ {
			if m.Cars[k].Driver != byte(9-k) {
				t.Fatalf("computer drivers: %+v", m.Cars)
			}
		}
	}
	// only the host's game speaks for the computer cars
	me := cs[1].last(EvMatch).Slot
	h.state(cs[1], 1.0, 0, me)
	if !bytes.Equal(cs[0].slots, []byte{me}) || !bytes.Equal(cs[2].slots, []byte{me}) {
		t.Fatalf("foreign car accepted: %v", cs[0].slots)
	}
	h.state(cs[0], 1.0, 0, 1, 2, 3, 4, 5, cs[0].last(EvMatch).Slot)
	if len(cs[2].slots) != 7 {
		t.Fatalf("host's cars: %v", cs[2].slots)
	}
	// no late joining
	d := h.client("7.1.1.1:5000", "D")
	h.event(d, Event{Kind: EvWatch, On: true})
	if len(d.last(EvLobby).Offers) != 0 {
		t.Fatal("running race listed")
	}
}

func TestFieldWithoutComputers(t *testing.T) {
	h := newHarness(t)
	cs := field(t, h, 3, 5, false)
	lineUp(t, h, cs, []byte{1, 2})
	if m := cs[0].last(EvMatch); len(m.Cars) != 3 {
		t.Fatalf("match: %+v", m)
	}
}

func TestRoomLeaving(t *testing.T) {
	h := newHarness(t)
	cs := field(t, h, 3, 4, true)
	h.event(cs[2], Event{Kind: EvLeave})
	if r := cs[0].last(EvRoom); len(r.Cars) != 2 {
		t.Fatalf("room: %+v", r)
	}
	h.event(cs[0], Event{Kind: EvLeave})
	if e := cs[1].last(EvError); e == nil || e.ErrNo != ErrRoomClosed {
		t.Fatalf("host gone: %+v", cs[1].events)
	}
	if len(h.sv.rooms) != 0 || h.sv.sessions[cs[1].token].room != nil {
		t.Fatal("room kept")
	}
}

func TestNewHost(t *testing.T) {
	h := newHarness(t)
	cs := field(t, h, 3, 4, true)
	lineUp(t, h, cs, []byte{3})
	h.event(cs[0], Event{Kind: EvLap, Slot: 0, Laps: 1, Ms: 30000})
	h.event(cs[0], Event{Kind: EvLeave})
	slot := cs[0].last(EvMatch).Slot
	if o := cs[1].last(EvOpp); o == nil || o.What != EvLeave || o.Slot != slot {
		t.Fatalf("leave: %+v", o)
	}
	var host *fakeClient
	for _, c := range cs[1:] {
		if e := c.last(EvHost); e == nil {
			t.Fatal("no new host")
		} else if e.HostSlot == c.last(EvMatch).Slot {
			host = c
		}
	}
	if host == nil {
		t.Fatal("the new host is nobody")
	}
	other := cs[1]
	if other == host {
		other = cs[2]
	}
	h.state(host, 40, 0, host.last(EvMatch).Slot)
	if len(other.slots) != 2 {
		t.Fatalf("computer car of the new host: %v", other.slots)
	}
	h.event(host, Event{Kind: EvLap, Slot: 0, Laps: 2, Ms: 60000})
	if o := other.last(EvOpp); o.What != EvLap || o.Slot != 0 || o.Laps != 2 {
		t.Fatalf("lap: %+v", o)
	}
}

func TestFieldResult(t *testing.T) {
	h := newHarness(t)
	cs := field(t, h, 2, 4, true)
	lineUp(t, h, cs, []byte{3, 4})
	a, b := cs[0].last(EvMatch).Slot, cs[1].last(EvMatch).Slot
	fin := func(c *fakeClient, slot byte, ms uint32) {
		h.event(c, Event{Kind: EvLap, Slot: slot, Laps: 1, Ms: 30000})
		h.event(c, Event{Kind: EvFinish, Slot: slot, Ms: ms})
	}
	fin(cs[0], 0, 90000)
	h.state(cs[0], 89, 1, a)
	h.state(cs[1], 89, b)
	if cs[0].last(EvResult) != nil {
		t.Fatal("decided while others could still be faster")
	}
	h.state(cs[0], 91, 1, a)
	h.state(cs[1], 91, b)
	if r := cs[1].last(EvResult); r == nil || r.Settled != 1 || r.Order[0] != 0 {
		t.Fatalf("first place: %+v", r)
	}
	h.event(cs[1], Event{Kind: EvWrecked, Slot: b})
	fin(cs[0], a, 95000)
	// the last computer car gets a minute, then it is over
	for i := 0; i < 20; i++ {
		h.now = h.now.Add(2 * time.Second)
		h.state(cs[0], 96, 1)
		h.state(cs[1], 96, b)
		h.sv.Tick(h.now)
	}
	if r := cs[0].last(EvResult); r.Settled == 4 {
		t.Fatal("closed too early")
	}
	for i := 0; i < 11; i++ {
		h.now = h.now.Add(2 * time.Second)
		h.state(cs[0], 97, 1)
		h.state(cs[1], 97, b)
		h.sv.Tick(h.now)
	}
	if r := cs[1].last(EvResult); r.Settled != 4 || !bytes.Equal(r.Order, []byte{0, a, 1, b}) {
		t.Fatalf("final order: %+v", r)
	}
}

func TestNotReady(t *testing.T) {
	h := newHarness(t)
	cs := field(t, h, 3, 3, false)
	h.event(cs[0], Event{Kind: EvGo})
	h.event(cs[0], Event{Kind: EvReady})
	h.event(cs[1], Event{Kind: EvReady})
	for i := 0; i < 12; i++ {
		if i < 10 && cs[0].last(EvStart) != nil {
			t.Fatal("started too early")
		}
		h.now = h.now.Add(2 * time.Second)
		for _, c := range cs {
			h.send(c, PktAck, nil)
		}
		h.sv.Tick(h.now)
	}
	if cs[0].last(EvStart) == nil || cs[1].last(EvStart) == nil || cs[2].last(EvStart) != nil {
		t.Fatal("no start without the slow one")
	}
	if o := cs[1].last(EvOpp); o == nil || o.What != EvLeave || o.Slot != cs[2].last(EvMatch).Slot {
		t.Fatalf("the slow one: %+v", o)
	}
}

// The oldest game version is told to everybody, without a session.
func TestAskVersion(t *testing.T) {
	var got []byte
	sv := NewServer(time.Unix(1000, 0), 1, func(addr string, data []byte) { got = data })
	sv.MinGame = "1.12.3"
	sv.Handle(goldenPackets()["askversion"], "a", time.Unix(1001, 0))
	if !bytes.Equal(got, goldenPackets()["version"]) {
		t.Fatalf("got %x", got)
	}
	if len(sv.sessions) != 0 {
		t.Fatal("a session was opened")
	}
}

func TestPlayersList(t *testing.T) {
	h := newHarness(t)
	a := h.client("1.1.1.1:5000", "Ann")
	b := h.client("2.2.2.2:6000", "Bob")
	h.client("3.3.3.3:7000", "WINDOWS NAME") // an older game: never says what it does
	h.event(b, Event{Kind: EvDoing, Doing: DoingSingleplayer, Track: "big_dipper"})
	if a.last(EvPlayers) != nil {
		t.Fatal("list sent without being asked for")
	}
	h.event(a, Event{Kind: EvAskPlayers, On: true})
	l := a.last(EvPlayers)
	if l == nil || l.Online != 2 || len(l.Players) != 2 {
		t.Fatalf("list: %+v", l)
	}
	if p := l.Players[0]; p.Name != "Bob" || p.Doing != DoingSingleplayer || p.Track != "big_dipper" || p.OfferID != 0 {
		t.Fatalf("Bob: %+v", p)
	}
	if p := l.Players[1]; p.Name != "" || p.Doing != DoingUnknown {
		t.Fatalf("older game shown: %+v", p)
	}
	// only sent when something has changed
	n := len(a.events)
	lobbyTick(h)
	if len(a.events) != n {
		t.Fatalf("unchanged list sent again: %+v", a.events[n:])
	}
	// an open race, with the way in
	h.event(b, Event{Kind: EvOffer, Track: "camel_back", Size: 2})
	lobbyTick(h)
	p := a.last(EvPlayers).Players[0]
	if p.Doing != DoingOffer || p.Track != "camel_back" || p.OfferID == 0 {
		t.Fatalf("offer: %+v", p)
	}
	h.event(a, Event{Kind: EvTake, OfferID: p.OfferID})
	lobbyTick(h)
	if p := a.last(EvPlayers).Players[0]; p.Doing != DoingRace || p.OfferID != 0 {
		t.Fatalf("race: %+v", p)
	}
	h.event(b, Event{Kind: EvLeave})
	h.event(b, Event{Kind: EvDoing, Doing: DoingRace, Track: "x"}) // not for the game to tell
	lobbyTick(h)
	if p := a.last(EvPlayers).Players[0]; p.Doing != DoingUnknown || p.Track != "" {
		t.Fatalf("made up: %+v", p)
	}
	h.event(a, Event{Kind: EvAskPlayers})
	n = len(a.events)
	h.send(b, PktBye, nil)
	lobbyTick(h)
	if len(a.events) != n {
		t.Fatalf("still sent: %+v", a.events[n:])
	}
}
