package main

import (
	"encoding/hex"
	"flag"
	"math"
	"os"
	"reflect"
	"strings"
	"testing"
)

var update = flag.Bool("update", false, "rewrite testdata/*.hex")

// The golden messages; tests/run_tests.gd builds the same ones in GDScript.
func goldenState() CarState {
	return CarState{
		T: 12.345, Pos: [3]float64{123.456, -7.89, 1000.001},
		Rot: [4]float64{0.1, -0.9, 0.3, 0.3},
		Vel: [3]float64{12.344, -3.21, 45.678}, AngVel: [3]float64{0.1234, -2.3456, 11.0},
		Steer: -0.3, Throttle: 0.8, Brake: 0.12,
		Boosting: true, Held: true, State: 1, Boost: 7, Crack: 0.4, Holes: 2,
	}
}

func goldenOffers() []Offer {
	return []Offer{
		{ID: 513, Name: "Max", Color: [3]byte{34, 102, 221}, Track: "camel_back", Players: 3, Size: 9, Fill: true},
		{ID: 7, Name: "Jöhn", Color: [3]byte{255, 128, 0}, Track: "big_dipper", Rules: RuleSuper, Players: 1, Size: 2},
	}
}

func goldenPlayers() []OnlinePlayer {
	return []OnlinePlayer{
		{Name: "Jöhn", Color: [3]byte{255, 128, 0}, Doing: DoingOffer, Track: "big_dipper", OfferID: 513},
		{Color: [3]byte{34, 102, 221}},
	}
}

func goldenCars() []Car {
	return []Car{
		{Driver: 4},
		{Driver: Human, Name: "Max", Color: [3]byte{34, 102, 221}},
		{Driver: Human, Name: "Jöhn", Color: [3]byte{255, 128, 0}},
	}
}

// goldenBytes: 16 bytes counting up from v.
func goldenBytes(v byte) []byte {
	b := make([]byte, 16)
	for i := range b {
		b[i] = v + byte(i)
	}
	return b
}

func goldenLines() []BoardLine {
	return []BoardLine{{ID: 0xDEADBEEF, Name: "MAX", Ms: 65432}, {ID: 7, Name: "JÖHN", Ms: 71234, Flags: EntryNoAssist | EntryOwn}}
}

func goldenPackets() map[string][]byte {
	return map[string][]byte{
		"state":      Packet(Header{Type: PktState, Seq: 65535, Ack: 2, Token: 0xDEADBEEF}, JoinStates([]SlotState{{Slot: 3, Raw: EncodeState(goldenState())}, {Slot: 0, Raw: EncodeState(goldenState())}})),
		"askversion": Packet(Header{Type: PktAskVersion}, nil),
		"version":    Packet(Header{Type: PktVersion}, []byte("\x061.12.3")),
		"hello":      Packet(Header{Type: PktHello, Seq: 1}, EncodeHello(Hello{Version: Version, Color: [3]byte{255, 128, 0}, Name: "Jöhn"})),
		"join": Packet(Header{Type: PktEvent, Seq: 7, Ack: 0, Token: 42},
			EncodeEvent(Event{ID: 1, Kind: EvJoin, Mode: JoinCreate, Code: "abcd", Track: "camel_back", Rules: RuleSuper})),
		"match": Packet(Header{Type: PktEvent, Seq: 9, Ack: 4, Token: 42},
			EncodeEvent(Event{ID: 3, Kind: EvMatch, Slot: 2, HostSlot: 1, Track: "camel_back", Cars: goldenCars()})),
		"room": Packet(Header{Type: PktEvent, Seq: 10, Ack: 4, Token: 42},
			EncodeEvent(Event{ID: 4, Kind: EvRoom, Code: "ABCD", Track: "camel_back", Rules: RuleSuper, Size: 9, Fill: true, Host: true, Cars: goldenCars()[1:]})),
		"go": Packet(Header{Type: PktEvent, Seq: 15, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 5, Kind: EvGo, Drivers: []byte{4, 10, 0}})),
		"finish": Packet(Header{Type: PktEvent, Seq: 16, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 6, Kind: EvFinish, Slot: 3, Ms: 99000, BestMs: 31000})),
		"opp": Packet(Header{Type: PktEvent, Seq: 17, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 7, Kind: EvOpp, Slot: 3, What: EvLap, Laps: 2, Ms: 64000})),
		"result": Packet(Header{Type: PktEvent, Seq: 18, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 8, Kind: EvResult, Settled: 1, Order: []byte{2, 0, 1}})),
		"lobby": Packet(Header{Type: PktEvent, Seq: 11, Ack: 2, Token: 42},
			EncodeEvent(Event{ID: 5, Kind: EvLobby, Online: 300, Offers: goldenOffers()})),
		"offer": Packet(Header{Type: PktEvent, Seq: 12, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 2, Kind: EvOffer, Track: "big_dipper", Rules: RuleSuper | RuleNoPitchAssist, Size: 9, Fill: true})),
		"take": Packet(Header{Type: PktEvent, Seq: 13, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 3, Kind: EvTake, OfferID: 513})),
		"track": Packet(Header{Type: PktEvent, Seq: 14, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 4, Kind: EvTrack, Part: 1, Parts: 3, Data: []byte{0x78, 0x9c, 0x01, 0xff}})),
		"askboard": Packet(Header{Type: PktEvent, Seq: 19, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 9, Kind: EvAskBoard, Track: "camel_back", Super: true, Hash: goldenBytes(16), Key: goldenBytes(160)})),
		"board": Packet(Header{Type: PktEvent, Seq: 20, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 10, Kind: EvBoard, Track: "camel_back", Super: true, Count: 37, Place: 12, Ms: 71234, Lines: goldenLines()})),
		"record": Packet(Header{Type: PktEvent, Seq: 21, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 11, Kind: EvRecord, Track: "camel_back", Hash: goldenBytes(16), Key: goldenBytes(160), Ms: 71234, NoAssist: true, DriveOf: 79})),
		"place": Packet(Header{Type: PktEvent, Seq: 22, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 12, Kind: EvPlace, Track: "camel_back", Super: true, Status: PlaceOn, Place: 4, Count: 37})),
		"drive": Packet(Header{Type: PktEvent, Seq: 23, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 13, Kind: EvDrive, DrivePart: 78, DriveOf: 79, Data: []byte{1, 2, 0xff}})),
		"askdrive": Packet(Header{Type: PktEvent, Seq: 24, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 14, Kind: EvAskDrive, Track: "camel_back", Super: true, Hash: goldenBytes(16), EntryID: 0xDEADBEEF})),
		"forget": Packet(Header{Type: PktEvent, Seq: 25, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 15, Kind: EvForget, Key: goldenBytes(160)})),
		"doing": Packet(Header{Type: PktEvent, Seq: 26, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 16, Kind: EvDoing, Doing: DoingSingleplayer, Track: "camel_back"})),
		"players": Packet(Header{Type: PktEvent, Seq: 27, Ack: 5, Token: 42},
			EncodeEvent(Event{ID: 17, Kind: EvPlayers, Online: 300, Players: goldenPlayers()})),
	}
}

func TestGolden(t *testing.T) {
	for name, pkt := range goldenPackets() {
		file := "testdata/" + name + ".hex"
		if *update {
			os.MkdirAll("testdata", 0o755)
			if err := os.WriteFile(file, []byte(hex.EncodeToString(pkt)+"\n"), 0o644); err != nil {
				t.Fatal(err)
			}
			continue
		}
		want, err := os.ReadFile(file)
		if err != nil {
			t.Fatal(err)
		}
		if got := hex.EncodeToString(pkt); got != strings.TrimSpace(string(want)) {
			t.Errorf("%s:\n got %s\nwant %s", name, got, strings.TrimSpace(string(want)))
		}
	}
}

func TestStateChuteFlag(t *testing.T) {
	s := goldenState()
	s.Chute = true
	s.State = 5
	d, err := DecodeState(EncodeState(s))
	if err != nil {
		t.Fatal(err)
	}
	if !d.Chute || d.State != 5 {
		t.Errorf("chute %v state %d", d.Chute, d.State)
	}
	s.Chute = false
	if d, _ = DecodeState(EncodeState(s)); d.Chute {
		t.Error("chute set without a parachute")
	}
}

func TestStateRoundTrip(t *testing.T) {
	s := goldenState()
	enc := EncodeState(s)
	if len(enc) != StateSize {
		t.Fatalf("state size %d", len(enc))
	}
	d, err := DecodeState(enc)
	if err != nil {
		t.Fatal(err)
	}
	for k := 0; k < 3; k++ {
		if math.Abs(d.Pos[k]-s.Pos[k]) > 0.0006 || math.Abs(d.Vel[k]-s.Vel[k]) > 0.006 || math.Abs(d.AngVel[k]-s.AngVel[k]) > 0.0006 {
			t.Errorf("axis %d: %+v", k, d)
		}
	}
	// q and -q are the same rotation
	dot := 0.0
	for i := range s.Rot {
		dot += s.Rot[i] * d.Rot[i]
	}
	if math.Abs(dot) < 0.99999 {
		t.Errorf("rotation %v vs %v (dot %f)", d.Rot, s.Rot, dot)
	}
	if !d.Boosting || d.Reverse || !d.Held || d.State != 1 || d.Boost != 7 || d.Holes != 2 {
		t.Errorf("flags %+v", d)
	}
}

func TestQuatPrecision(t *testing.T) {
	worst := 0.0
	for i := 0; i < 2000; i++ {
		a := float64(i) * 0.37
		qt := [4]float64{math.Sin(a) * 0.3, math.Cos(a*1.3) * 0.6, math.Sin(a*0.7) * 0.5, math.Cos(a) * 0.4}
		n := math.Sqrt(qt[0]*qt[0] + qt[1]*qt[1] + qt[2]*qt[2] + qt[3]*qt[3])
		for k := range qt {
			qt[k] /= n
		}
		d := UnpackQuat(PackQuat(qt))
		dot := 0.0
		for k := range qt {
			dot += qt[k] * d[k]
		}
		ang := 2 * math.Acos(math.Min(1, math.Abs(dot))) * 180 / math.Pi
		worst = math.Max(worst, ang)
	}
	if worst > 0.25 {
		t.Errorf("worst rotation error %.3f deg", worst)
	}
}

func TestEventRoundTrip(t *testing.T) {
	for _, e := range []Event{
		{ID: 1, Kind: EvJoin, Mode: JoinCode, Code: "XKCD", Track: "big_dipper"},
		{ID: 2, Kind: EvStart, DropMs: 123456},
		{ID: 3, Kind: EvFinish, Slot: 2, Ms: 99000, BestMs: 31000},
		{ID: 4, Kind: EvOpp, Slot: 8, What: EvLap, Laps: 2, Ms: 64000},
		{ID: 5, Kind: EvResult, Settled: 2, Order: []byte{1, 0}},
		{ID: 12, Kind: EvRoom, Code: "XKCD", Track: "big_dipper", Size: 4, Cars: goldenCars()},
		{ID: 13, Kind: EvMatch, Slot: 2, HostSlot: 1, Track: "big_dipper", Cars: goldenCars()},
		{ID: 14, Kind: EvGo, Drivers: []byte{1, 2}},
		{ID: 15, Kind: EvHost, HostSlot: 7},
		{ID: 16, Kind: EvWrecked, Slot: 5},
		{ID: 18, Kind: EvAskBoard, Track: "a", Hash: goldenBytes(1), Key: goldenBytes(2)},
		{ID: 19, Kind: EvBoard, Track: "a", Super: true, Count: 2, Place: 2, Ms: 71234, Lines: goldenLines()},
		{ID: 20, Kind: EvRecord, Track: "a", Hash: goldenBytes(1), Key: goldenBytes(2), Ms: 5, NoAssist: true, DriveOf: 3},
		{ID: 21, Kind: EvPlace, Track: "a", Status: PlaceLater, Place: 1, Count: 2},
		{ID: 22, Kind: EvDrive, DrivePart: 1, DriveOf: 2, Data: []byte{9}},
		{ID: 23, Kind: EvAskDrive, Track: "a", Hash: goldenBytes(1), EntryID: 99},
		{ID: 24, Kind: EvForget, Key: goldenBytes(2)},
		{ID: 17, Kind: EvLap, Slot: 5, Laps: 1, Ms: 30000},
		{ID: 6, Kind: EvWatch, On: true},
		{ID: 25, Kind: EvDoing, Doing: DoingLeague, Track: "big_dipper"},
		{ID: 26, Kind: EvAskPlayers, On: true},
		{ID: 27, Kind: EvPlayers, Online: 2, Players: goldenPlayers()},
		{ID: 7, Kind: EvLobby, Online: 3, Offers: goldenOffers()},
		{ID: 8, Kind: EvOffer, Track: "little_ramp", Rules: RuleNoPitchAssist, Size: 5},
		{ID: 9, Kind: EvTake, OfferID: 65535},
		{ID: 10, Kind: EvTrack, Part: 2, Parts: 5, Data: []byte("hello")},
		{ID: 11, Kind: EvTrack, Part: 0, Parts: 1, Data: []byte{}},
	} {
		d, err := DecodeEvent(EncodeEvent(e))
		if err != nil || !reflect.DeepEqual(d, e) {
			t.Errorf("%+v -> %+v (%v)", e, d, err)
		}
	}
	if _, err := DecodeEvent([]byte{1}); err == nil {
		t.Error("short event accepted")
	}
}
