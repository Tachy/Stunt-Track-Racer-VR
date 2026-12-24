package main

// Server core: sessions, rooms, the reliable event layer and the referee.
// No sockets here: Handle() takes a received packet, Tick() runs resends and
// timeouts, and every outgoing packet goes through the send callback. One
// goroutine owns all of it (see main.go), so nothing is locked.

import (
	"bytes"
	"log"
	"math/rand"
	"sort"
	"time"
)

const (
	SessionTimeout = 5 * time.Second
	ResendInterval = 100 * time.Millisecond
	DropDelayMs    = 3000
	MaxSessions    = 256
	MaxPerIP       = 10
	MaxQueue       = 64
	RatePerSecond  = 120 // packets per session and second
	MaxSpeed       = 150 // m/s, STATE above this is dropped
	MinLapMs       = 5000
	// LobbyInterval: the LOBBY list goes out at most this often.
	LobbyInterval = 500 * time.Millisecond
	// FinishSlackMs: a finisher wins once the other car's race clock is this
	// far past the finish time without a FINISH of its own.
	FinishSlackMs = 500
	// ReadyTimeout: who is not ready so long after the first one is left out.
	ReadyTimeout = 20 * time.Second
	// CloseAfter the last player is done the race ends, whoever still drives.
	CloseAfter = 60 * time.Second
	// RecordTimeout: an upload without a new part for so long is dropped.
	RecordTimeout = 30 * time.Second
	// RecordsPerMinute: laps one address may offer, and drives it may ask for.
	RecordsPerMinute = 20
	// DriveWindow: so many parts of a drive are under way at once.
	DriveWindow = 5
)

type outEvent struct {
	ev       Event
	lastSent time.Time
}

type Session struct {
	Token    uint32
	Addr     string
	IP       string
	Name     string
	Color    [3]byte
	lastSeen time.Time

	sendSeq   uint16
	nextOutID uint16
	out       []outEvent
	inAck     uint16 // last reliable event id handled in order

	watching bool // gets the LOBBY list

	told    bool // has sent DOING; before that others do not see the name
	doing   byte
	track   string
	listing bool   // gets the PLAYERS list
	listed  []byte // the last one sent

	// upload: the TRACK parts received so far, of uploadParts; the next
	// OFFER / JOIN (create) takes them along
	upload      [][]byte
	uploadParts int

	room     *Room
	slot     int // place in the line-up, -1 before the start
	ready    bool
	stateSeq uint16
	hasState bool

	record *upload // the lap being sent by the player
	drive  []Event // parts of a drive still to be sent to the player

	rateWindow time.Time
	rateCount  int
}

// upload is a lap on its way to a leaderboard.
type upload struct {
	board    *Board
	player   string
	ms       uint32
	noAssist bool
	parts    int
	got      int
	data     []byte
	last     time.Time
}

// raceCar is one car of a running race.
type raceCar struct {
	Car
	player   *Session // nil: a computer driver (the host's game drives it)
	finished bool
	finishMs uint32
	wrecked  bool
	left     bool
	laps     int
	raceMs   uint32 // race clock of the latest STATE
}

func (c *raceCar) isOut() bool { return (c.wrecked || c.left) && !c.finished }
func (c *raceCar) done() bool  { return c.finished || c.wrecked || c.left }

type Room struct {
	Code      string
	OfferID   uint16 // != 0: listed in the LOBBY while waiting
	Track     string
	Rules     byte
	Size      int
	Fill      bool
	TrackData [][]byte   // shared track of the host (TRACK parts)
	Players   []*Session // still here, the host first (until the start)
	Host      *Session   // its game drives the computer cars
	Cars      []*raceCar // the line-up, from MATCH on
	Started   bool       // MATCH sent
	Racing    bool       // START sent
	Final     bool       // the last RESULT sent
	settled   int
	readyAt   time.Time // the first player was ready
	idleAt    time.Time // the last player was done
}

func (r *Room) full() bool { return len(r.Players) >= r.Size }

type Server struct {
	start    time.Time
	sessions map[uint32]*Session
	byAddr   map[string]*Session
	rooms    map[string]*Room
	quick    *Room
	rng      *rand.Rand

	Boards *Boards
	asked  map[string]int // laps and drives per address in this minute
	askedT time.Time

	nextOffer  uint16
	lobbyDirty bool
	lobbySent  time.Time
	listSent   time.Time
	send       func(addr string, data []byte)
	Verbose    bool
	MinGame    string // oldest game version that may be played ("": any)
}

func NewServer(start time.Time, seed int64, send func(addr string, data []byte)) *Server {
	boards, err := NewBoards("", seed)
	if err != nil {
		panic(err) // the built-in track list is broken
	}
	return &Server{
		Boards:   boards,
		asked:    map[string]int{},
		start:    start,
		sessions: map[uint32]*Session{},
		byAddr:   map[string]*Session{},
		rooms:    map[string]*Room{},
		rng:      rand.New(rand.NewSource(seed)),
		send:     send,
	}
}

func (sv *Server) logf(format string, args ...any) {
	if sv.Verbose {
		log.Printf(format, args...)
	}
}

func (sv *Server) ms(now time.Time) uint32 { return uint32(now.Sub(sv.start).Milliseconds()) }

// --- sending -----------------------------------------------------------------------

func (sv *Server) sendPkt(s *Session, typ byte, payload []byte) {
	s.sendSeq++
	sv.send(s.Addr, Packet(Header{Type: typ, Seq: s.sendSeq, Ack: s.inAck, Token: s.Token}, payload))
}

// queue sends a reliable event now and keeps it until acknowledged.
func (sv *Server) queue(s *Session, e Event, now time.Time) {
	s.nextOutID++
	e.ID = s.nextOutID
	s.out = append(s.out, outEvent{ev: e, lastSent: now})
	sv.sendPkt(s, PktEvent, EncodeEvent(e))
}

// --- receiving ---------------------------------------------------------------------

func ipOf(addr string) string {
	for i := len(addr) - 1; i >= 0; i-- {
		if addr[i] == ':' {
			return addr[:i]
		}
	}
	return addr
}

func (sv *Server) Handle(data []byte, addr string, now time.Time) {
	h, body, err := ParseHeader(data)
	if err != nil {
		return
	}
	if h.Type == PktHello {
		sv.hello(body, addr, now)
		return
	}
	if h.Type == PktAskVersion {
		w := Writer{}
		w.Str(sv.MinGame)
		sv.send(addr, Packet(Header{Type: PktVersion}, w.B))
		return
	}
	s := sv.sessions[h.Token]
	if s == nil || h.Token == 0 {
		return
	}
	if s.Addr != addr {
		// NAT rebinding: the token proves the session, follow the new port
		delete(sv.byAddr, s.Addr)
		s.Addr = addr
		sv.byAddr[addr] = s
	}
	if now.Sub(s.rateWindow) >= time.Second {
		s.rateWindow = now
		s.rateCount = 0
	}
	s.rateCount++
	if s.rateCount > RatePerSecond {
		return
	}
	s.lastSeen = now
	// cumulative ack of our reliable events
	n := 0
	for _, o := range s.out {
		if o.ev.ID == h.Ack || SeqNewer(h.Ack, o.ev.ID) {
			n++
		} else {
			break
		}
	}
	s.out = s.out[n:]

	switch h.Type {
	case PktPing:
		r := Reader{B: body}
		cms := r.U32()
		if r.Err == nil {
			w := Writer{}
			w.U32(cms)
			w.U32(sv.ms(now))
			sv.sendPkt(s, PktPong, w.B)
		}
	case PktState:
		sv.state(s, h, body, now)
	case PktEvent:
		e, err := DecodeEvent(body)
		if err == nil && e.ID == s.inAck+1 {
			s.inAck = e.ID
			sv.event(s, e, now)
		}
		if sv.sessions[s.Token] != nil {
			sv.sendPkt(s, PktAck, nil)
		}
	case PktBye:
		sv.drop(s, now, "bye")
	}
}

func (sv *Server) hello(body []byte, addr string, now time.Time) {
	hl, err := DecodeHello(body)
	if err != nil {
		return
	}
	s := sv.byAddr[addr]
	if s == nil {
		ip := ipOf(addr)
		perIP := 0
		for _, o := range sv.sessions {
			if o.IP == ip {
				perIP++
			}
		}
		if len(sv.sessions) >= MaxSessions || perIP >= MaxPerIP {
			return
		}
		s = &Session{Addr: addr, IP: ip, slot: -1}
		for s.Token == 0 || sv.sessions[s.Token] != nil {
			s.Token = sv.rng.Uint32()
		}
		sv.sessions[s.Token] = s
		sv.byAddr[addr] = s
		sv.lobbyDirty = true
		sv.logf("hello %q from %s (token %08x)", hl.Name, addr, s.Token)
	}
	s.Name = hl.Name
	s.Color = hl.Color
	s.lastSeen = now
	w := Writer{}
	w.U32(s.Token)
	w.U32(sv.ms(now))
	sv.sendPkt(s, PktWelcome, w.B)
	if hl.Version != Version {
		sv.queue(s, Event{Kind: EvError, ErrNo: ErrVersion}, now)
	}
}

// state forwards the states of the cars s drives to the others of the room
// (newest only, sane values only).
func (sv *Server) state(s *Session, h Header, body []byte, now time.Time) {
	r := s.room
	if r == nil || !r.Started || (s.hasState && !SeqNewer(h.Seq, s.stateSeq)) {
		return
	}
	var good []SlotState
	for _, e := range SplitStates(body) {
		c := r.car(s, e.Slot)
		st, err := DecodeState(e.Raw)
		if c == nil || err != nil || st.Speed() > MaxSpeed {
			continue
		}
		c.raceMs = uint32(st.T * 1000)
		good = append(good, e)
	}
	if len(good) == 0 {
		return
	}
	s.hasState = true
	s.stateSeq = h.Seq
	out := JoinStates(good)
	for _, p := range r.Players {
		if p != s {
			sv.sendPkt(p, PktState, out)
		}
	}
	sv.checkResult(r, now)
}

// car returns the car at slot if the game of s drives it, else nil.
func (r *Room) car(s *Session, slot byte) *raceCar {
	if int(slot) >= len(r.Cars) {
		return nil
	}
	c := r.Cars[slot]
	if c.player == s || (c.player == nil && r.Host == s) {
		return c
	}
	return nil
}

func (sv *Server) event(s *Session, e Event, now time.Time) {
	r := s.room
	switch e.Kind {
	case EvJoin:
		if r == nil {
			sv.join(s, e, now)
		}
	case EvGo:
		if r != nil && !r.Started && r.Host == s && len(r.Players) >= 2 {
			sv.match(r, e.Drivers, now)
		}
	case EvReady:
		if r != nil && r.Started && !s.ready {
			s.ready = true
			if r.readyAt.IsZero() {
				r.readyAt = now
			}
			sv.checkStart(r, now)
		}
	case EvLap, EvFinish, EvWrecked:
		if r == nil || !r.Racing {
			return
		}
		c := r.car(s, e.Slot)
		if c == nil || c.done() {
			return
		}
		switch {
		case e.Kind == EvLap && int(e.Laps) == c.laps+1 && e.Ms >= uint32(e.Laps)*MinLapMs:
			c.laps = int(e.Laps)
			sv.relay(r, s, Event{Kind: EvOpp, Slot: e.Slot, What: EvLap, Laps: e.Laps, Ms: e.Ms}, now)
		case e.Kind == EvFinish && c.laps > 0:
			c.finished = true
			c.finishMs = e.Ms
			sv.relay(r, s, Event{Kind: EvOpp, Slot: e.Slot, What: EvFinish, Laps: byte(c.laps), Ms: e.Ms}, now)
		case e.Kind == EvWrecked:
			c.wrecked = true
			sv.relay(r, s, Event{Kind: EvOpp, Slot: e.Slot, What: EvWrecked, Laps: byte(c.laps), Ms: c.raceMs}, now)
		}
		sv.checkResult(r, now)
	case EvLeave:
		sv.leave(s, now)
	case EvWatch:
		s.watching = e.On
		if e.On {
			sv.sendLobby(s, now)
		}
	case EvDoing:
		s.told = true
		s.doing, s.track = e.Doing, e.Track
		if e.Doing > DoingEditor { // the others are not for the game to tell
			s.doing, s.track = DoingUnknown, ""
		}
	case EvAskPlayers:
		s.listing, s.listed = e.On, nil
		sv.sendPlayers(s, now)
	case EvOffer:
		if r != nil && r.Started {
			return
		}
		sv.leave(s, now) // an offer of its own before: replaced
		sv.offer(s, e, now)
	case EvTake:
		sv.take(s, e.OfferID, now)
	case EvTrack:
		sv.receiveTrack(s, e)
	case EvAskBoard:
		sv.sendBoard(s, e, now)
	case EvRecord:
		sv.offerRecord(s, e, now)
	case EvDrive:
		sv.receiveDrive(s, e, now)
	case EvAskDrive:
		sv.askDrive(s, e, now)
	case EvForget:
		n, err := sv.Boards.Forget(playerOf(e.Key))
		if err != nil {
			log.Printf("forget: %v", err)
		}
		sv.logf("%q took %d laps off the boards", s.Name, n)
	}
}

// relay sends e to everybody in the room but s.
func (sv *Server) relay(r *Room, s *Session, e Event, now time.Time) {
	for _, p := range r.Players {
		if p != s {
			sv.queue(p, e, now)
		}
	}
}

// --- rooms -------------------------------------------------------------------------

const codeLetters = "ABCDEFGHJKLMNPQRSTUVWXYZ" // no I/O: easy to tell from 1/0

func (sv *Server) newCode() string {
	for {
		b := make([]byte, 4)
		for i := range b {
			b[i] = codeLetters[sv.rng.Intn(len(codeLetters))]
		}
		if sv.rooms[string(b)] == nil {
			return string(b)
		}
	}
}

func (sv *Server) join(s *Session, e Event, now time.Time) {
	var r *Room
	switch e.Mode {
	case JoinQuick:
		if sv.quick != nil {
			r = sv.quick
		}
	case JoinCode:
		r = sv.rooms[e.Code]
		if r == nil {
			sv.logf("room %q: %q refused (no such room)", e.Code, s.Name)
			sv.queue(s, Event{Kind: EvError, ErrNo: ErrRoomNotFound}, now)
			return
		}
		if r.Started || r.full() {
			sv.logf("room %s: %q refused (full or started)", r.Code, s.Name)
			sv.queue(s, Event{Kind: EvError, ErrNo: ErrRoomFull}, now)
			return
		}
	}
	if r != nil {
		sv.enter(s, r, now)
		return
	}
	// create (also: first quick-match player waits in a fresh room)
	r = sv.open(s, e.Track, e.Rules, 2, false, now)
	if e.Mode == JoinQuick {
		sv.quick = r
	}
	sv.sendRoom(r, now)
}

// open makes a room with s as its host.
func (sv *Server) open(s *Session, track string, rules byte, size int, fill bool, now time.Time) *Room {
	r := &Room{Code: sv.newCode(), Track: track, Rules: rules, Size: size, Fill: fill, TrackData: s.takeUpload(), Host: s}
	sv.rooms[r.Code] = r
	sv.attach(s, r)
	sv.logf("room %s opened by %q (track %s, %d cars)", r.Code, s.Name, r.Track, r.Size)
	return r
}

// enter puts s into the waiting room r. A race of two starts right away.
func (sv *Server) enter(s *Session, r *Room, now time.Time) {
	sv.attach(s, r)
	sv.logf("room %s: %q joined (%d of %d)", r.Code, s.Name, len(r.Players), r.Size)
	if r.OfferID != 0 {
		sv.lobbyDirty = true
	}
	// the shared track first: the reliable events arrive in order
	for i, d := range r.TrackData {
		sv.queue(s, Event{Kind: EvTrack, Part: byte(i), Parts: byte(len(r.TrackData)), Data: d}, now)
	}
	sv.sendRoom(r, now)
	if r.Size == 2 {
		sv.match(r, nil, now)
	}
}

// sendRoom tells everybody in a waiting room who is there.
func (sv *Server) sendRoom(r *Room, now time.Time) {
	var cars []Car
	for _, p := range r.Players {
		cars = append(cars, Car{Driver: Human, Name: p.Name, Color: p.Color})
	}
	for _, p := range r.Players {
		sv.queue(p, Event{Kind: EvRoom, Code: r.Code, Track: r.Track, Rules: r.Rules,
			Size: byte(r.Size), Fill: r.Fill, Host: p == r.Host, Cars: cars}, now)
	}
}

// match lines the cars up - the computer drivers in front, the players
// behind them in drawn order (of two players alone the host first) - and
// sends MATCH.
func (sv *Server) match(r *Room, drivers []byte, now time.Time) {
	if !r.Fill {
		drivers = nil
	}
	if free := r.Size - len(r.Players); len(drivers) > free {
		drivers = drivers[:free]
	}
	for _, d := range drivers {
		r.Cars = append(r.Cars, &raceCar{Car: Car{Driver: d}})
	}
	order := append([]*Session{}, r.Players...)
	if r.Size > 2 {
		sv.rng.Shuffle(len(order), func(i, j int) { order[i], order[j] = order[j], order[i] })
	}
	for _, p := range order {
		p.slot = len(r.Cars)
		r.Cars = append(r.Cars, &raceCar{Car: Car{Driver: Human, Name: p.Name, Color: p.Color}, player: p})
	}
	r.Started = true
	if sv.quick == r {
		sv.quick = nil
	}
	if r.OfferID != 0 {
		sv.lobbyDirty = true
	}
	cars := make([]Car, len(r.Cars))
	for i, c := range r.Cars {
		cars[i] = c.Car
	}
	for _, p := range r.Players {
		sv.queue(p, Event{Kind: EvMatch, Slot: byte(p.slot), HostSlot: byte(r.Host.slot), Track: r.Track, Rules: r.Rules, Cars: cars}, now)
	}
	sv.logf("room %s: match of %d players and %d computer drivers on %s", r.Code, len(r.Players), len(drivers), r.Track)
}

// checkStart sends START once everybody is ready; who takes too long is
// left out.
func (sv *Server) checkStart(r *Room, now time.Time) {
	if !r.Started || r.Racing || r.readyAt.IsZero() {
		return
	}
	var late []*Session
	for _, p := range r.Players {
		if !p.ready {
			late = append(late, p)
		}
	}
	if len(late) > 0 && now.Sub(r.readyAt) < ReadyTimeout {
		return
	}
	r.Racing = true
	for _, p := range late {
		sv.logf("room %s: %q is not ready", r.Code, p.Name)
		sv.queue(p, Event{Kind: EvError, ErrNo: ErrRoomClosed}, now)
		sv.leave(p, now)
	}
	drop := sv.ms(now) + DropDelayMs
	for _, p := range r.Players {
		sv.queue(p, Event{Kind: EvStart, DropMs: drop}, now)
	}
	sv.logf("room %s: start, drop at %d", r.Code, drop)
}

// offer opens a room listed in the LOBBY.
func (sv *Server) offer(s *Session, e Event, now time.Time) {
	sv.nextOffer++
	if sv.nextOffer == 0 {
		sv.nextOffer = 1
	}
	r := sv.open(s, e.Track, e.Rules, min(max(int(e.Size), 2), MaxCars), e.Fill, now)
	r.OfferID = sv.nextOffer
	sv.lobbyDirty = true
	sv.sendRoom(r, now)
}

// receiveTrack collects the TRACK parts of a session (part 0 starts anew,
// anything out of line or too big drops the upload).
func (sv *Server) receiveTrack(s *Session, e Event) {
	if e.Part == 0 {
		s.upload, s.uploadParts = nil, int(e.Parts)
	}
	if int(e.Part) != len(s.upload) || int(e.Parts) != s.uploadParts || s.uploadParts > MaxTrackParts || len(e.Data) > MaxTrackPart {
		s.upload, s.uploadParts = nil, 0
		return
	}
	s.upload = append(s.upload, e.Data)
}

// takeUpload hands over a complete upload (nil if none) and clears it.
func (s *Session) takeUpload() [][]byte {
	d := s.upload
	if len(d) == 0 || len(d) != s.uploadParts {
		d = nil
	}
	s.upload, s.uploadParts = nil, 0
	return d
}

func (sv *Server) findOffer(id uint16) *Room {
	for _, r := range sv.rooms {
		if r.OfferID == id && !r.Started {
			return r
		}
	}
	return nil
}

// take joins an open offer (an offer of its own is withdrawn first).
func (sv *Server) take(s *Session, id uint16, now time.Time) {
	if s.room != nil && s.room.Started {
		return
	}
	r := sv.findOffer(id)
	if r == nil || r == s.room {
		sv.logf("offer %d: %q refused (gone or its own)", id, s.Name)
		sv.queue(s, Event{Kind: EvError, ErrNo: ErrOfferGone}, now)
		return
	}
	if r.full() {
		sv.logf("room %s: %q refused (full)", r.Code, s.Name)
		sv.queue(s, Event{Kind: EvError, ErrNo: ErrRoomFull}, now)
		return
	}
	sv.leave(s, now)
	sv.enter(s, r, now)
}

// openOffers lists the waiting rooms with a free place that s is not in,
// oldest first.
func (sv *Server) openOffers(s *Session) []Offer {
	var list []Offer
	for _, r := range sv.rooms {
		if r.OfferID != 0 && !r.Started && !r.full() && s.room != r {
			list = append(list, Offer{ID: r.OfferID, Name: r.Host.Name, Color: r.Host.Color, Track: r.Track, Rules: r.Rules,
				Players: byte(len(r.Players)), Size: byte(r.Size), Fill: r.Fill})
		}
	}
	sort.Slice(list, func(i, j int) bool { return SeqNewer(list[j].ID, list[i].ID) })
	return list
}

func (sv *Server) sendLobby(s *Session, now time.Time) {
	sv.queue(s, Event{Kind: EvLobby, Online: uint16(len(sv.sessions)), Offers: sv.openOffers(s)}, now)
}

// playersFor lists the others who are online: open races first, then by name.
func (sv *Server) playersFor(s *Session) []OnlinePlayer {
	var others []*Session
	for _, o := range sv.sessions {
		if o != s {
			others = append(others, o)
		}
	}
	sort.Slice(others, func(i, j int) bool { return others[i].Token < others[j].Token })
	var list []OnlinePlayer
	for _, o := range others {
		p := OnlinePlayer{Color: o.Color, Doing: o.doing, Track: o.track}
		if r := o.room; r != nil {
			p.Track = r.Track
			switch {
			case r.Started:
				p.Doing = DoingRace
			case r.Host == o && r.OfferID != 0:
				p.Doing = DoingOffer
				if !r.full() && s.room != r {
					p.OfferID = r.OfferID
				}
			default:
				p.Doing = DoingWaiting
			}
		}
		// the name of an older game may be one its player never chose; who
		// is in a room shows it there anyway
		if o.told || o.room != nil {
			p.Name = o.Name
		}
		list = append(list, p)
	}
	sort.SliceStable(list, func(i, j int) bool {
		a, b := list[i], list[j]
		if (a.OfferID != 0) != (b.OfferID != 0) {
			return a.OfferID != 0
		}
		if (a.Name != "") != (b.Name != "") {
			return a.Name != ""
		}
		return a.Name < b.Name
	})
	return list
}

// sendPlayers sends the PLAYERS list if s wants it and it has changed.
func (sv *Server) sendPlayers(s *Session, now time.Time) {
	if !s.listing {
		return
	}
	list := sv.playersFor(s)
	e := Event{Kind: EvPlayers, Online: uint16(len(list)), Players: list}
	if enc := EncodeEvent(e); !bytes.Equal(enc, s.listed) {
		s.listed = enc
		sv.queue(s, e, now)
	}
}

func (sv *Server) attach(s *Session, r *Room) {
	s.room = r
	s.slot = -1
	s.ready, s.hasState = false, false
	r.Players = append(r.Players, s)
}

// leave takes a player out of its room; the others keep racing.
func (sv *Server) leave(s *Session, now time.Time) {
	r := s.room
	if r == nil {
		return
	}
	s.room = nil
	for i, p := range r.Players {
		if p == s {
			r.Players = append(r.Players[:i:i], r.Players[i+1:]...)
			break
		}
	}
	sv.logf("room %s: %q left (%d of %d)", r.Code, s.Name, len(r.Players), r.Size)
	if r.OfferID != 0 && !r.Started {
		sv.lobbyDirty = true
	}
	switch {
	case !r.Started && r.Host == s:
		// the host gave up its offer: the others are told
		for _, p := range r.Players {
			p.room = nil
			sv.logf("room %s: %q sent out (the host gave up)", r.Code, p.Name)
			sv.queue(p, Event{Kind: EvError, ErrNo: ErrRoomClosed}, now)
		}
		r.Players = nil
	case !r.Started:
		sv.sendRoom(r, now)
	default:
		c := r.Cars[s.slot]
		if !c.done() {
			c.left = true
		}
		sv.relay(r, s, Event{Kind: EvOpp, Slot: byte(s.slot), What: EvLeave, Laps: byte(c.laps), Ms: c.raceMs}, now)
		if r.Host == s && len(r.Players) > 0 {
			sv.newHost(r, now)
		}
		sv.checkStart(r, now)
		sv.checkResult(r, now)
	}
	if len(r.Players) == 0 {
		delete(sv.rooms, r.Code)
		if sv.quick == r {
			sv.quick = nil
		}
		sv.logf("room %s closed", r.Code)
	}
}

// newHost hands the computer cars to another game: the first player still
// racing, else any.
func (sv *Server) newHost(r *Room, now time.Time) {
	r.Host = r.Players[0]
	for _, p := range r.Players {
		if !r.Cars[p.slot].done() {
			r.Host = p
			break
		}
	}
	for _, p := range r.Players {
		sv.queue(p, Event{Kind: EvHost, HostSlot: byte(r.Host.slot)}, now)
	}
	sv.logf("room %s: %q is the host now", r.Code, r.Host.Name)
}

// order sorts the cars: finishers by time, then who still drives by laps,
// then who is out.
func (r *Room) order() []byte {
	ids := make([]byte, len(r.Cars))
	for i := range ids {
		ids[i] = byte(i)
	}
	sort.SliceStable(ids, func(i, j int) bool {
		a, b := r.Cars[ids[i]], r.Cars[ids[j]]
		if a.finished != b.finished {
			return a.finished
		}
		if a.finished {
			return a.finishMs < b.finishMs
		}
		if a.isOut() != b.isOut() {
			return b.isOut()
		}
		if a.laps != b.laps {
			return a.laps > b.laps
		}
		return a.raceMs > b.raceMs
	})
	return ids
}

// checkResult sends RESULT when more places are certain: a finisher's once
// every car still driving is past its time, all of them at the end.
func (sv *Server) checkResult(r *Room, now time.Time) {
	if !r.Racing || r.Final || len(r.Players) == 0 {
		return
	}
	driving, players := 0, 0
	soonest := uint32(1<<32 - 1) // race clock of the car furthest behind in time
	for _, c := range r.Cars {
		if c.done() {
			continue
		}
		driving++
		if c.player != nil {
			players++
		}
		soonest = min(soonest, c.raceMs)
	}
	if players > 0 {
		r.idleAt = time.Time{}
	} else if r.idleAt.IsZero() {
		r.idleAt = now
	}
	order := r.order()
	settled := 0
	for _, i := range order {
		c := r.Cars[i]
		if !c.finished || (driving > 0 && soonest <= c.finishMs+FinishSlackMs) {
			break
		}
		settled++
	}
	if driving == 0 || (!r.idleAt.IsZero() && now.Sub(r.idleAt) >= CloseAfter) {
		settled = len(order)
		r.Final = true
	}
	if settled <= r.settled && !r.Final {
		return
	}
	r.settled = settled
	for _, p := range r.Players {
		sv.queue(p, Event{Kind: EvResult, Settled: byte(settled), Order: order}, now)
	}
	sv.logf("room %s: order %v, %d settled", r.Code, order, settled)
}

// --- leaderboards ------------------------------------------------------------------

func (sv *Server) sendBoard(s *Session, e Event, now time.Time) {
	out := Event{Kind: EvBoard, Track: e.Track, Super: e.Super}
	if bd := sv.Boards.Get(e.Track, e.Super, e.Hash); bd != nil {
		player := playerOf(e.Key)
		out.Count = uint16(len(bd.Entries))
		if at, own := bd.Own(player); own != nil {
			out.Place, out.Ms = uint16(at), own.Ms
		}
		for _, en := range bd.Entries[:min(len(bd.Entries), BoardShown)] {
			l := BoardLine{ID: en.ID, Name: en.Name, Ms: en.Ms}
			if en.NoAssist {
				l.Flags |= EntryNoAssist
			}
			if player != "" && en.Player == player {
				l.Flags |= EntryOwn
			}
			out.Lines = append(out.Lines, l)
		}
	}
	sv.queue(s, out, now)
}

// busy counts laps and drives per address; true: too many this minute.
func (sv *Server) busy(s *Session, now time.Time) bool {
	if now.Sub(sv.askedT) >= time.Minute {
		sv.askedT = now
		sv.asked = map[string]int{}
	}
	sv.asked[s.IP]++
	return sv.asked[s.IP] > RecordsPerMinute
}

func (sv *Server) place(s *Session, bd *Board, track string, super bool, status byte, at int, now time.Time) {
	e := Event{Kind: EvPlace, Track: track, Super: super, Status: status, Place: uint16(at)}
	if bd != nil {
		e.Count = uint16(len(bd.Entries))
	}
	sv.queue(s, e, now)
}

// offerRecord answers a lap: is its drive wanted?
func (sv *Server) offerRecord(s *Session, e Event, now time.Time) {
	s.record = nil
	bd := sv.Boards.Get(e.Track, e.Super, e.Hash)
	player := playerOf(e.Key)
	switch {
	case bd == nil || player == "" || e.Ms == 0 || e.DriveOf == 0 || e.DriveOf > MaxDriveParts:
		sv.place(s, bd, e.Track, e.Super, PlaceRefused, 0, now)
	case !bd.Wants(player, e.Ms):
		at, _ := bd.Own(player)
		sv.place(s, bd, e.Track, e.Super, PlaceSlow, at, now)
	case sv.busy(s, now):
		sv.place(s, bd, e.Track, e.Super, PlaceLater, 0, now)
	default:
		s.record = &upload{board: bd, player: player, ms: e.Ms, noAssist: e.NoAssist, parts: int(e.DriveOf), last: now}
		sv.place(s, bd, e.Track, e.Super, PlaceSend, 0, now)
	}
}

func (sv *Server) receiveDrive(s *Session, e Event, now time.Time) {
	u := s.record
	if u == nil {
		return
	}
	track, super := u.board.Track.ID, u.board.Super
	if int(e.DrivePart) != u.got || int(e.DriveOf) != u.parts || len(e.Data) > MaxTrackPart {
		s.record = nil
		sv.place(s, u.board, track, super, PlaceRefused, 0, now)
		return
	}
	u.data = append(u.data, e.Data...)
	u.got++
	u.last = now
	if u.got < u.parts {
		return
	}
	s.record = nil
	if err := checkDrive(u.board.Track, u.ms, u.data); err != nil {
		log.Printf("lap of %q on %s refused: %v", s.Name, boardName(track, super), err)
		sv.place(s, u.board, track, super, PlaceRefused, 0, now)
		return
	}
	at, err := sv.Boards.Add(u.board, u.player, s.Name, u.ms, u.noAssist, u.data, now)
	if err != nil {
		log.Printf("board %s: %v", boardName(track, super), err)
		sv.place(s, u.board, track, super, PlaceLater, 0, now)
		return
	}
	if at == 0 {
		sv.place(s, u.board, track, super, PlaceSlow, 0, now)
		return
	}
	sv.logf("%q: place %d on %s", s.Name, at, boardName(track, super))
	sv.place(s, u.board, track, super, PlaceOn, at, now)
}

// askDrive sends the drive of an entry in DRIVE parts (pumpDrive); a single
// part 0 of 0: it is gone.
func (sv *Server) askDrive(s *Session, e Event, now time.Time) {
	s.drive = nil
	bd := sv.Boards.Get(e.Track, e.Super, e.Hash)
	var data []byte
	if bd != nil && !sv.busy(s, now) {
		data = sv.Boards.Drive(bd, e.EntryID)
	}
	if len(data) == 0 {
		sv.queue(s, Event{Kind: EvDrive}, now)
		return
	}
	n := (len(data) + MaxTrackPart - 1) / MaxTrackPart
	for i := 0; i < n; i++ {
		s.drive = append(s.drive, Event{Kind: EvDrive, DrivePart: uint16(i), DriveOf: uint16(n),
			Data: data[i*MaxTrackPart : min((i+1)*MaxTrackPart, len(data))]})
	}
}

// pumpDrive sends the next part of a drive, one per tick.
func (sv *Server) pumpDrive(s *Session, now time.Time) {
	if len(s.drive) > 0 && len(s.out) < DriveWindow {
		sv.queue(s, s.drive[0], now)
		s.drive = s.drive[1:]
	}
}

// --- timers ------------------------------------------------------------------------

func (sv *Server) drop(s *Session, now time.Time, why string) {
	sv.leave(s, now)
	delete(sv.sessions, s.Token)
	delete(sv.byAddr, s.Addr)
	sv.lobbyDirty = true
	sv.logf("session %q dropped (%s)", s.Name, why)
}

// Tick resends unacknowledged events, drops silent sessions and sends the
// LOBBY list to its watchers when it changed.
func (sv *Server) Tick(now time.Time) {
	for _, s := range sv.sessions {
		if now.Sub(s.lastSeen) > SessionTimeout || len(s.out) > MaxQueue {
			sv.drop(s, now, "timeout")
			continue
		}
		for i := range s.out {
			if now.Sub(s.out[i].lastSent) >= ResendInterval {
				s.out[i].lastSent = now
				sv.sendPkt(s, PktEvent, EncodeEvent(s.out[i].ev))
			}
		}
		sv.pumpDrive(s, now)
		if s.record != nil && now.Sub(s.record.last) > RecordTimeout {
			s.record = nil
		}
	}
	for _, r := range sv.rooms {
		sv.checkStart(r, now)
		if !r.idleAt.IsZero() {
			sv.checkResult(r, now)
		}
	}
	if now.Sub(sv.listSent) >= LobbyInterval {
		sv.listSent = now
		for _, s := range sv.sessions {
			sv.sendPlayers(s, now)
		}
	}
	if sv.lobbyDirty && now.Sub(sv.lobbySent) >= LobbyInterval {
		sv.lobbyDirty = false
		sv.lobbySent = now
		for _, s := range sv.sessions {
			if s.watching {
				sv.sendLobby(s, now)
			}
		}
	}
}
