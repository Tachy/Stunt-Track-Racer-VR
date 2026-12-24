package main

// Binary encoding of the online protocol (docs/net-protocol.md). Mirrors
// scripts/net/net_codec.gd; both are checked against testdata/*.hex.

import (
	"encoding/binary"
	"errors"
	"math"
	"strings"
)

const (
	Magic      = 0xB1
	Version    = 6
	MaxOffers  = 20 // entries in one LOBBY
	HeaderSize = 10
	StateSize  = 36
	MaxStr     = 32
	MaxCars    = 9   // places in a room
	Human      = 255 // Car.Driver of a car driven by a player
	// A shared track goes in TRACK events of at most MaxTrackPart bytes,
	// at most MaxTrackParts of them.
	MaxTrackPart  = 1000
	MaxTrackParts = 16
)

// Race rules (one byte, set by whoever offers the race, passed on as it
// comes): the super league, the flight pitch assist switched off.
const (
	RuleSuper         = 1
	RuleNoPitchAssist = 2
)

// packet types
const (
	PktHello   = 1
	PktWelcome = 2
	PktPing    = 3
	PktPong    = 4
	PktState   = 5
	PktEvent   = 6
	PktAck     = 7
	PktBye     = 8
	// Outside a session and the same in every protocol version: which game
	// version is needed at least?
	PktAskVersion = 9
	PktVersion    = 10
)

// reliable events
const (
	EvJoin    = 1
	EvRoom    = 2
	EvMatch   = 3
	EvReady   = 4
	EvStart   = 5
	EvLap     = 6
	EvFinish  = 7
	EvWrecked = 8
	EvLeave   = 9
	EvOpp     = 10
	EvResult  = 11
	EvError   = 12
	EvWatch   = 13
	EvLobby   = 14
	EvOffer   = 15
	EvTake    = 16
	EvTrack   = 17
	EvGo      = 18
	EvHost    = 19
	// leaderboards
	EvAskBoard = 20
	EvBoard    = 21
	EvRecord   = 22
	EvPlace    = 23
	EvDrive    = 24
	EvAskDrive = 25
	EvForget   = 26
	// who is online
	EvDoing      = 27
	EvAskPlayers = 28
	EvPlayers    = 29
)

// What a player is doing: told by the game (DOING), the last three known
// to the server.
const (
	DoingUnknown      = 0
	DoingMenu         = 1
	DoingSingleplayer = 2
	DoingLeague       = 3
	DoingEditor       = 4
	DoingOffer        = 5 // waits in a room it has opened
	DoingWaiting      = 6 // waits in the room of another player
	DoingRace         = 7 // online race
)

const (
	JoinQuick  = 0
	JoinCreate = 1
	JoinCode   = 2
)

const (
	ErrRoomNotFound = 1
	ErrRoomFull     = 2
	ErrVersion      = 3
	ErrOfferGone    = 4
	ErrRoomClosed   = 5
)

// What becomes of a lap (PLACE)
const (
	PlaceSend    = 0 // it would get onto the list: send the drive
	PlaceOn      = 1 // it is on the list
	PlaceSlow    = 2 // not good enough (or no better than the own one there)
	PlaceRefused = 3 // not a lap of this track, or no such list
	PlaceLater   = 4 // too much at once: try again later
)

// EntryNoAssist, EntryOwn: flags of an entry in BOARD.
const (
	EntryNoAssist = 1
	EntryOwn      = 2
)

// MaxDriveParts of MaxTrackPart bytes: a packed drive.
const MaxDriveParts = 256

var errShort = errors.New("short packet")

// MaxPlayers in one PLAYERS event (it has to fit into one packet).
const MaxPlayers = 20

// OnlinePlayer is a line of the list of who is online.
type OnlinePlayer struct {
	Name    string // "": the game has not told what it is doing (an older version)
	Color   [3]byte
	Doing   byte
	Track   string
	OfferID uint16 // its open race with a free place, 0: none
}

type Header struct {
	Type  byte
	Seq   uint16
	Ack   uint16
	Token uint32
}

// Writer appends little-endian values to a byte slice.
type Writer struct{ B []byte }

func (w *Writer) U8(v byte)    { w.B = append(w.B, v) }
func (w *Writer) U16(v uint16) { w.B = binary.LittleEndian.AppendUint16(w.B, v) }
func (w *Writer) U32(v uint32) { w.B = binary.LittleEndian.AppendUint32(w.B, v) }
func (w *Writer) I8(v int8)    { w.U8(byte(v)) }
func (w *Writer) I16(v int16)  { w.U16(uint16(v)) }
func (w *Writer) I24(v int32) {
	if v < -0x800000 {
		v = -0x800000
	} else if v > 0x7FFFFF {
		v = 0x7FFFFF
	}
	u := uint32(v) & 0xFFFFFF
	w.B = append(w.B, byte(u), byte(u>>8), byte(u>>16))
}
func (w *Writer) Str(s string) {
	for len(s) > MaxStr {
		r := []rune(s)
		s = string(r[:len(r)-1])
	}
	w.U8(byte(len(s)))
	w.B = append(w.B, s...)
}
func (w *Writer) Code(code string) {
	c := strings.ToUpper(code) + "    "
	w.B = append(w.B, c[:4]...)
}
func (w *Writer) Color(c [3]byte) { w.B = append(w.B, c[0], c[1], c[2]) }

// Reader reads little-endian values; Err is set once data runs out.
type Reader struct {
	B   []byte
	Err error
}

func (r *Reader) take(n int) []byte {
	if r.Err != nil || len(r.B) < n {
		r.Err = errShort
		return make([]byte, n)
	}
	v := r.B[:n]
	r.B = r.B[n:]
	return v
}
func (r *Reader) U8() byte    { return r.take(1)[0] }
func (r *Reader) U16() uint16 { return binary.LittleEndian.Uint16(r.take(2)) }
func (r *Reader) U32() uint32 { return binary.LittleEndian.Uint32(r.take(4)) }
func (r *Reader) I8() int8    { return int8(r.U8()) }
func (r *Reader) I16() int16  { return int16(r.U16()) }
func (r *Reader) I24() int32 {
	b := r.take(3)
	v := int32(b[0]) | int32(b[1])<<8 | int32(b[2])<<16
	if v&0x800000 != 0 {
		v -= 0x1000000
	}
	return v
}
func (r *Reader) Str() string {
	n := int(r.U8())
	return string(r.take(n))
}
func (r *Reader) Bytes(n int) []byte { return append([]byte{}, r.take(n)...) }
func (r *Reader) Code() string       { return strings.TrimSpace(string(r.take(4))) }
func (r *Reader) Color() [3]byte     { b := r.take(3); return [3]byte{b[0], b[1], b[2]} }

func Packet(h Header, payload []byte) []byte {
	w := Writer{B: make([]byte, 0, HeaderSize+len(payload))}
	w.U8(Magic)
	w.U8(h.Type)
	w.U16(h.Seq)
	w.U16(h.Ack)
	w.U32(h.Token)
	w.B = append(w.B, payload...)
	return w.B
}

func ParseHeader(data []byte) (Header, []byte, error) {
	if len(data) < HeaderSize || data[0] != Magic {
		return Header{}, nil, errShort
	}
	r := Reader{B: data[1:]}
	h := Header{Type: r.U8(), Seq: r.U16(), Ack: r.U16(), Token: r.U32()}
	return h, r.B, nil
}

// SeqNewer reports whether a is newer than b with 16-bit wrap-around.
func SeqNewer(a, b uint16) bool {
	d := a - b
	return d != 0 && d < 0x8000
}

// --- car state -----------------------------------------------------------------------

type CarState struct {
	T        float64 // race time, s
	Pos      [3]float64
	Rot      [4]float64 // x, y, z, w
	Vel      [3]float64
	AngVel   [3]float64
	Steer    float64
	Throttle float64
	Brake    float64
	Boosting bool
	Reverse  bool
	Held     bool
	Airborne bool
	Chute    bool // parachute attached
	State    byte // 0 hold .. 5 wrecked
	Boost    byte
	Crack    float64
	Holes    byte
}

func clampI(v, lo, hi int64) int64 {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}

func q(v, scale float64, lo, hi int64) int64 { return clampI(int64(math.Round(v*scale)), lo, hi) }

// PackQuat stores a rotation as "smallest three".
func PackQuat(qt [4]float64) uint32 {
	n := math.Sqrt(qt[0]*qt[0] + qt[1]*qt[1] + qt[2]*qt[2] + qt[3]*qt[3])
	if n > 0 {
		for i := range qt {
			qt[i] /= n
		}
	}
	big := 0
	for i := 1; i < 4; i++ {
		if math.Abs(qt[i]) > math.Abs(qt[big]) {
			big = i
		}
	}
	sgn := 1.0
	if qt[big] < 0 {
		sgn = -1
	}
	bits := uint32(big) << 30
	shift := 20
	for i := 0; i < 4; i++ {
		if i == big {
			continue
		}
		v := clampI(int64(math.Round((qt[i]*sgn*math.Sqrt2+1)*0.5*1023)), 0, 1023)
		bits |= uint32(v) << shift
		shift -= 10
	}
	return bits
}

func UnpackQuat(bits uint32) [4]float64 {
	big := int(bits>>30) & 3
	var c [4]float64
	shift := 20
	sum := 0.0
	for i := 0; i < 4; i++ {
		if i == big {
			continue
		}
		v := float64((bits>>shift)&1023)/1023*2 - 1
		c[i] = v / math.Sqrt2
		sum += c[i] * c[i]
		shift -= 10
	}
	c[big] = math.Sqrt(math.Max(0, 1-sum))
	return c
}

func EncodeState(s CarState) []byte {
	w := Writer{B: make([]byte, 0, StateSize)}
	w.U32(uint32(q(s.T, 1000, 0, math.MaxUint32)))
	for k := 0; k < 3; k++ {
		w.I24(int32(q(s.Pos[k], 1000, -0x800000, 0x7FFFFF)))
	}
	w.U32(PackQuat(s.Rot))
	for k := 0; k < 3; k++ {
		w.I16(int16(q(s.Vel[k], 100, -32768, 32767)))
	}
	for k := 0; k < 3; k++ {
		w.I16(int16(q(s.AngVel[k], 1000, -32768, 32767)))
	}
	w.I8(int8(q(s.Steer, 127, -127, 127)))
	w.U8(byte(q(s.Throttle, 255, 0, 255)))
	w.U8(byte(q(s.Brake, 255, 0, 255)))
	var flags byte
	if s.Boosting {
		flags |= 1
	}
	if s.Reverse {
		flags |= 2
	}
	if s.Held {
		flags |= 4
	}
	if s.Airborne {
		flags |= 8
	}
	if s.Chute {
		flags |= 128
	}
	flags |= (s.State & 7) << 4
	w.U8(flags)
	w.U8(s.Boost)
	w.U8(byte(q(s.Crack, 255, 0, 255)))
	w.U8(s.Holes)
	return w.B
}

func DecodeState(p []byte) (CarState, error) {
	if len(p) < StateSize {
		return CarState{}, errShort
	}
	r := Reader{B: p}
	var s CarState
	s.T = float64(r.U32()) / 1000
	for k := 0; k < 3; k++ {
		s.Pos[k] = float64(r.I24()) / 1000
	}
	s.Rot = UnpackQuat(r.U32())
	for k := 0; k < 3; k++ {
		s.Vel[k] = float64(r.I16()) / 100
	}
	for k := 0; k < 3; k++ {
		s.AngVel[k] = float64(r.I16()) / 1000
	}
	s.Steer = float64(r.I8()) / 127
	s.Throttle = float64(r.U8()) / 255
	s.Brake = float64(r.U8()) / 255
	flags := r.U8()
	s.Boosting = flags&1 != 0
	s.Reverse = flags&2 != 0
	s.Held = flags&4 != 0
	s.Airborne = flags&8 != 0
	s.Chute = flags&128 != 0
	s.State = (flags >> 4) & 7
	s.Boost = r.U8()
	s.Crack = float64(r.U8()) / 255
	s.Holes = r.U8()
	return s, r.Err
}

// SlotState is one entry of a STATE packet: a car's place and its state as
// it came (StateSize bytes).
type SlotState struct {
	Slot byte
	Raw  []byte
}

func SplitStates(p []byte) []SlotState {
	var out []SlotState
	for len(p) >= 1+StateSize && len(out) < MaxCars {
		out = append(out, SlotState{Slot: p[0], Raw: p[1 : 1+StateSize]})
		p = p[1+StateSize:]
	}
	return out
}

func JoinStates(list []SlotState) []byte {
	var out []byte
	for _, s := range list {
		out = append(append(out, s.Slot), s.Raw...)
	}
	return out
}

func (s CarState) Speed() float64 {
	return math.Sqrt(s.Vel[0]*s.Vel[0] + s.Vel[1]*s.Vel[1] + s.Vel[2]*s.Vel[2])
}

// --- messages --------------------------------------------------------------------------

type Hello struct {
	Version byte
	Color   [3]byte
	Name    string
}

func EncodeHello(h Hello) []byte {
	w := Writer{}
	w.U8(h.Version)
	w.Color(h.Color)
	w.Str(h.Name)
	return w.B
}

func DecodeHello(p []byte) (Hello, error) {
	r := Reader{B: p}
	h := Hello{Version: r.U8(), Color: r.Color(), Name: r.Str()}
	return h, r.Err
}

// Offer is one open race in the LOBBY list.
type Offer struct {
	ID    uint16
	Name  string
	Color [3]byte
	Track string
	Rules byte
	// Players of Size places are taken; Fill: computer drivers take the rest
	Players byte
	Size    byte
	Fill    bool
}

// Car is one place in the line-up (MATCH), its index the place on the grid:
// a player (Driver == Human) or a computer driver. In ROOM: a player waiting.
type Car struct {
	Driver byte
	Name   string
	Color  [3]byte
}

// BoardLine is one entry of a leaderboard as sent in BOARD.
type BoardLine struct {
	ID    uint32
	Name  string
	Ms    uint32
	Flags byte
}

// Event is one reliable message: id, kind and its fields (only those of the kind).
type Event struct {
	Doing   byte           // DOING
	Players []OnlinePlayer // PLAYERS
	ID      uint16
	Kind    byte
	// JOIN
	Mode  byte
	Code  string
	Track string
	Rules byte // RuleSuper | RuleNoPitchAssist: set by whoever offers the race
	// ROOM / OFFER
	Size byte
	Fill bool
	Host bool // ROOM: the receiver opened the room
	// ROOM / MATCH
	Cars []Car
	// MATCH: the receiver's place; LAP / FINISH / WRECKED / OPP: the car's
	Slot byte
	// MATCH / HOST: the place of the player whose game drives the computer cars
	HostSlot byte
	// GO
	Drivers []byte
	// START
	DropMs uint32
	// LAP / FINISH / OPP
	Laps   byte
	Ms     uint32
	BestMs uint32
	What   byte
	// RESULT: the places of the grid in the order of the race; the first
	// Settled of them are final
	Order   []byte
	Settled byte
	// ERROR
	ErrNo byte
	// WATCH / LOBBY / TAKE
	On      bool
	Online  uint16
	Offers  []Offer
	OfferID uint16
	// TRACK
	Part  byte
	Parts byte
	Data  []byte
	// leaderboards: Track, Super and Hash (layout) name the list, Key the
	// player (zeros: nobody)
	Super     bool
	Hash      []byte
	Key       []byte
	NoAssist  bool
	DrivePart uint16 // DRIVE; RECORD: DriveParts announced
	DriveOf   uint16
	Status    byte
	Place     uint16
	Count     uint16
	EntryID   uint32
	Lines     []BoardLine
}

func writeCars(w *Writer, cars []Car) {
	w.U8(byte(len(cars)))
	for _, c := range cars {
		w.U8(c.Driver)
		w.Str(c.Name)
		w.Color(c.Color)
	}
}

func readCars(r *Reader) []Car {
	var out []Car
	n := int(r.U8())
	for i := 0; i < n && r.Err == nil; i++ {
		out = append(out, Car{Driver: r.U8(), Name: r.Str(), Color: r.Color()})
	}
	return out
}

func b2u(b bool) byte {
	if b {
		return 1
	}
	return 0
}

func EncodeEvent(e Event) []byte {
	w := Writer{}
	w.U16(e.ID)
	w.U8(e.Kind)
	switch e.Kind {
	case EvJoin:
		w.U8(e.Mode)
		w.Code(e.Code)
		w.Str(e.Track)
		w.U8(e.Rules)
	case EvRoom:
		w.Code(e.Code)
		w.Str(e.Track)
		w.U8(e.Rules)
		w.U8(e.Size)
		w.U8(b2u(e.Fill))
		w.U8(b2u(e.Host))
		writeCars(&w, e.Cars)
	case EvMatch:
		w.U8(e.Slot)
		w.U8(e.HostSlot)
		w.Str(e.Track)
		w.U8(e.Rules)
		writeCars(&w, e.Cars)
	case EvGo:
		w.U8(byte(len(e.Drivers)))
		w.B = append(w.B, e.Drivers...)
	case EvHost:
		w.U8(e.HostSlot)
	case EvWrecked:
		w.U8(e.Slot)
	case EvStart:
		w.U32(e.DropMs)
	case EvLap:
		w.U8(e.Slot)
		w.U8(e.Laps)
		w.U32(e.Ms)
	case EvFinish:
		w.U8(e.Slot)
		w.U32(e.Ms)
		w.U32(e.BestMs)
	case EvOpp:
		w.U8(e.Slot)
		w.U8(e.What)
		w.U8(e.Laps)
		w.U32(e.Ms)
	case EvResult:
		w.U8(e.Settled)
		w.U8(byte(len(e.Order)))
		w.B = append(w.B, e.Order...)
	case EvError:
		w.U8(e.ErrNo)
	case EvWatch:
		w.U8(b2u(e.On))
	case EvLobby:
		w.U16(e.Online)
		n := min(len(e.Offers), MaxOffers)
		w.U8(byte(n))
		for _, o := range e.Offers[:n] {
			w.U16(o.ID)
			w.Str(o.Name)
			w.Color(o.Color)
			w.Str(o.Track)
			w.U8(o.Rules)
			w.U8(o.Players)
			w.U8(o.Size)
			w.U8(b2u(o.Fill))
		}
	case EvOffer:
		w.Str(e.Track)
		w.U8(e.Rules)
		w.U8(e.Size)
		w.U8(b2u(e.Fill))
	case EvTake:
		w.U16(e.OfferID)
	case EvTrack:
		w.U8(e.Part)
		w.U8(e.Parts)
		w.U16(uint16(len(e.Data)))
		w.B = append(w.B, e.Data...)
	case EvAskBoard:
		w.Str(e.Track)
		w.U8(b2u(e.Super))
		w.B = append(append(w.B, e.Hash...), e.Key...)
	case EvBoard:
		w.Str(e.Track)
		w.U8(b2u(e.Super))
		w.U16(e.Count)
		w.U16(e.Place)
		w.U32(e.Ms)
		w.U8(byte(len(e.Lines)))
		for _, l := range e.Lines {
			w.U32(l.ID)
			w.Str(l.Name)
			w.U32(l.Ms)
			w.U8(l.Flags)
		}
	case EvRecord:
		w.Str(e.Track)
		w.U8(b2u(e.Super))
		w.B = append(append(w.B, e.Hash...), e.Key...)
		w.U32(e.Ms)
		w.U8(b2u(e.NoAssist))
		w.U16(e.DriveOf)
	case EvPlace:
		w.Str(e.Track)
		w.U8(b2u(e.Super))
		w.U8(e.Status)
		w.U16(e.Place)
		w.U16(e.Count)
	case EvDrive:
		w.U16(e.DrivePart)
		w.U16(e.DriveOf)
		w.U16(uint16(len(e.Data)))
		w.B = append(w.B, e.Data...)
	case EvAskDrive:
		w.Str(e.Track)
		w.U8(b2u(e.Super))
		w.B = append(w.B, e.Hash...)
		w.U32(e.EntryID)
	case EvForget:
		w.B = append(w.B, e.Key...)
	case EvDoing:
		w.U8(e.Doing)
		w.Str(e.Track)
	case EvAskPlayers:
		w.U8(b2u(e.On))
	case EvPlayers:
		w.U16(e.Online)
		n := min(len(e.Players), MaxPlayers)
		w.U8(byte(n))
		for _, p := range e.Players[:n] {
			w.Str(p.Name)
			w.Color(p.Color)
			w.U8(p.Doing)
			w.Str(p.Track)
			w.U16(p.OfferID)
		}
	}
	return w.B
}

func DecodeEvent(p []byte) (Event, error) {
	r := Reader{B: p}
	e := Event{ID: r.U16(), Kind: r.U8()}
	switch e.Kind {
	case EvJoin:
		e.Mode = r.U8()
		e.Code = r.Code()
		e.Track = r.Str()
		e.Rules = r.U8()
	case EvRoom:
		e.Code = r.Code()
		e.Track = r.Str()
		e.Rules = r.U8()
		e.Size = r.U8()
		e.Fill = r.U8() != 0
		e.Host = r.U8() != 0
		e.Cars = readCars(&r)
	case EvMatch:
		e.Slot = r.U8()
		e.HostSlot = r.U8()
		e.Track = r.Str()
		e.Rules = r.U8()
		e.Cars = readCars(&r)
	case EvGo:
		e.Drivers = append([]byte{}, r.take(int(r.U8()))...)
	case EvHost:
		e.HostSlot = r.U8()
	case EvWrecked:
		e.Slot = r.U8()
	case EvStart:
		e.DropMs = r.U32()
	case EvLap:
		e.Slot = r.U8()
		e.Laps = r.U8()
		e.Ms = r.U32()
	case EvFinish:
		e.Slot = r.U8()
		e.Ms = r.U32()
		e.BestMs = r.U32()
	case EvOpp:
		e.Slot = r.U8()
		e.What = r.U8()
		e.Laps = r.U8()
		e.Ms = r.U32()
	case EvResult:
		e.Settled = r.U8()
		e.Order = append([]byte{}, r.take(int(r.U8()))...)
	case EvError:
		e.ErrNo = r.U8()
	case EvWatch:
		e.On = r.U8() != 0
	case EvLobby:
		e.Online = r.U16()
		n := int(r.U8())
		for i := 0; i < n && r.Err == nil; i++ {
			e.Offers = append(e.Offers, Offer{ID: r.U16(), Name: r.Str(), Color: r.Color(), Track: r.Str(), Rules: r.U8(),
				Players: r.U8(), Size: r.U8(), Fill: r.U8() != 0})
		}
	case EvOffer:
		e.Track = r.Str()
		e.Rules = r.U8()
		e.Size = r.U8()
		e.Fill = r.U8() != 0
	case EvTake:
		e.OfferID = r.U16()
	case EvTrack:
		e.Part = r.U8()
		e.Parts = r.U8()
		e.Data = append([]byte{}, r.take(int(r.U16()))...)
	case EvAskBoard:
		e.Track = r.Str()
		e.Super = r.U8() != 0
		e.Hash = r.Bytes(HashSize)
		e.Key = r.Bytes(KeySize)
	case EvBoard:
		e.Track = r.Str()
		e.Super = r.U8() != 0
		e.Count = r.U16()
		e.Place = r.U16()
		e.Ms = r.U32()
		n := int(r.U8())
		for i := 0; i < n && r.Err == nil; i++ {
			e.Lines = append(e.Lines, BoardLine{ID: r.U32(), Name: r.Str(), Ms: r.U32(), Flags: r.U8()})
		}
	case EvRecord:
		e.Track = r.Str()
		e.Super = r.U8() != 0
		e.Hash = r.Bytes(HashSize)
		e.Key = r.Bytes(KeySize)
		e.Ms = r.U32()
		e.NoAssist = r.U8() != 0
		e.DriveOf = r.U16()
	case EvPlace:
		e.Track = r.Str()
		e.Super = r.U8() != 0
		e.Status = r.U8()
		e.Place = r.U16()
		e.Count = r.U16()
	case EvDrive:
		e.DrivePart = r.U16()
		e.DriveOf = r.U16()
		e.Data = r.Bytes(int(r.U16()))
	case EvAskDrive:
		e.Track = r.Str()
		e.Super = r.U8() != 0
		e.Hash = r.Bytes(HashSize)
		e.EntryID = r.U32()
	case EvForget:
		e.Key = r.Bytes(KeySize)
	case EvDoing:
		e.Doing = r.U8()
		e.Track = r.Str()
	case EvAskPlayers:
		e.On = r.U8() != 0
	case EvPlayers:
		e.Online = r.U16()
		n := int(r.U8())
		for i := 0; i < n && r.Err == nil; i++ {
			e.Players = append(e.Players, OnlinePlayer{Name: r.Str(), Color: r.Color(), Doing: r.U8(), Track: r.Str(), OfferID: r.U16()})
		}
	}
	return e, r.Err
}
