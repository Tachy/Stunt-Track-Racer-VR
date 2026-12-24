# Network protocol (online races of 2 to 9 cars)

UDP, little endian. Server: `server/` (Go). Client codec: `scripts/net/net_codec.gd`.
Both sides are checked against the golden vectors in `server/testdata/`.

## Model
Every client simulates its own car and sends its state 30 times per second.
The computer cars of a race are driven by the game of its *host* (at first
the player who opened the room). The server forwards the states to the
others and referees the race (rooms, line-up, start time, laps, order,
timeouts). It runs no physics.

Every car of a race has a *place* (slot): its index in the line-up of MATCH.
The server takes states and events of a car only from the game that drives
it: its player's, or the host's for a computer car.

## Packet header (10 bytes)

| offset | type | field |
|---|---|---|
| 0 | u8  | `magic` = 0xB1 (header format; the protocol version is in HELLO) |
| 1 | u8  | `type` |
| 2 | u16 | `seq`: packet counter of the sender (drops stale STATE packets) |
| 4 | u16 | `ack`: highest reliable event id received in order from the peer |
| 6 | u32 | `token`: session token (0 in HELLO) |

## Packet types

| type | name | dir | payload |
|---|---|---|---|
| 1 | HELLO | C→S | u8 version (6); any other version is refused, u8 r, u8 g, u8 b, str name |
| 2 | WELCOME | S→C | u32 token, u32 server_ms |
| 3 | PING | C→S | u32 client_ms |
| 4 | PONG | S→C | u32 client_ms, u32 server_ms |
| 5 | STATE | both | 1 to 9 × {u8 slot, car state (below)}: C→S all cars the sender drives, S→C those of one other game |
| 6 | EVENT | both | u16 event_id, u8 event type, data (reliable) |
| 7 | ACK | both | empty: only the header `ack` |
| 8 | BYE | C→S | empty: leave the server |
| 9 | ASK_VERSION | C→S | empty, without a session: which game version is needed? |
| 10 | VERSION | S→C | str oldest game version that may be played ("1.2.3"; empty: any) |

ASK_VERSION and VERSION must stay the same in every protocol version: games
of any age ask at their start, and an older one only tells the player to
update and ends.

`str` = u8 length + UTF-8 bytes (max 32). Times are milliseconds; the
server clock (`server_ms`) counts from server start.

### Reliable events
Event ids start at 1 per direction and session. The receiver handles only the
next expected id, acknowledges with the header `ack` (cumulative) and answers
every EVENT packet with an ACK. The sender resends all unacknowledged events
every 100 ms.

| event | name | dir | data |
|---|---|---|---|
| 1 | JOIN | C→S | u8 mode (0 quick, 1 create, 2 join), 4 bytes room code, str track, u8 rules |
| 2 | ROOM | S→C | 4 bytes room code, str track, u8 rules, u8 size, u8 fill, u8 host (1: you opened it), cars: the players waiting, sent to all of them whenever it changes |
| 3 | MATCH | S→C | u8 your slot, u8 the host's slot, str track, u8 rules, cars: the line-up |
| 4 | READY | C→S | empty: track built, cars on the crane |
| 5 | START | S→C | u32 drop time in server ms |
| 6 | LAP | C→S | u8 slot, u8 laps done, u32 race ms |
| 7 | FINISH | C→S | u8 slot, u32 race ms, u32 best lap ms |
| 8 | WRECKED | C→S | u8 slot |
| 9 | LEAVE | C→S | empty: retire / back to the menu |
| 10 | OPP | S→C | u8 slot, u8 kind (6 lap, 7 finish, 8 wrecked, 9 left), u8 laps, u32 ms |
| 11 | RESULT | S→C | u8 settled, u8 n, n × u8 slot: the order, the first `settled` of them final |
| 12 | ERROR | S→C | u8 code (1 room not found, 2 room full, 3 version, 4 offer gone, 5 room closed: the host gave up or you were not ready in time) |
| 13 | WATCH | C→S | u8 on: 1 = send me the LOBBY list, 0 = stop |
| 14 | LOBBY | S→C | u16 players online, u8 n (≤ 20), n × {u16 offer id, str name, u8 r, g, b, str track, u8 rules, u8 players, u8 size, u8 fill} |
| 15 | OFFER | C→S | str track, u8 rules, u8 size (2–9 cars), u8 fill (1: computer drivers take the free places): an open race in the list (replaces an own one) |
| 16 | TAKE | C→S | u16 offer id: enter the room of that open race |
| 17 | TRACK | both | u8 part, u8 parts (≤ 16), u16 n (≤ 1000), n bytes: part of a shared track |
| 18 | GO | C→S | u8 n, n × u8 driver: the host starts, with these computer drivers (as many as there are free places) |
| 19 | HOST | S→C | u8 slot: the game of this player drives the computer cars from now on |
| 20 | ASK_BOARD | C→S | list, 16 bytes player key (zeros: nobody) |
| 21 | BOARD | S→C | str track, u8 super, u16 entries, u16 own place (0: none), u32 own ms, u8 n (≤ 10), n × {u32 entry id, str name, u32 ms, u8 flags: bit 0 without pitch assist, bit 1 own} |
| 22 | RECORD | C→S | list, 16 bytes player key, u32 lap ms, u8 1 = without pitch assist, u16 parts of the packed drive (≤ 256) |
| 23 | PLACE | S→C | str track, u8 super, u8 status, u16 place, u16 entries |
| 24 | DRIVE | both | u16 part, u16 parts, u16 n (≤ 1000), n bytes: part of a packed drive; S→C 0 of 0 parts: it is gone |
| 25 | ASK_DRIVE | C→S | list, u32 entry id |
| 26 | FORGET | C→S | 16 bytes player key: remove all laps of this player |
| 27 | DOING | C→S | u8 what the player is doing (below), str track: after signing in and whenever it changes |
| 28 | ASK_PLAYERS | C→S | u8 on: 1 = send me PLAYERS now and whenever it changes, 0 = stop |
| 29 | PLAYERS | S→C | u16 others online, u8 n (≤ 20), n × {str name, u8 r, g, b, u8 doing, str track, u16 offer id (0: none to join)} |

`doing`: 0 unknown, 1 menu, 2 singleplayer, 3 league, 4 track editor; the
server fills in 5 offers a race, 6 waits in a room, 7 online race. The track
of an editor track is sent as `custom/`, without its name. A game that has
never sent DOING (before this event existed, its name may be the Windows user
name nobody chose) is listed with an empty name unless it is in a room.

`list` = str track, u8 super, 16 bytes layout hash of the track
(`LapRecords.track_hash`).

`cars` = u8 n, n × {u8 driver, str name, u8 r, g, b}; driver 255 = a player,
else an index into the computer drivers (`scripts/ai/drivers.gd`), whose name
and colour the game knows itself.

`rules` (set by whoever offers or creates the race, passed on as it comes): bit 0 super league (reserved: the game has one car class now and sends 0, also for `u8 super` in the events), bit 1 flight pitch assist off.

### Leaderboards
The server keeps the best 100 laps of every built-in track, for the standard
and the super class, one per player. A player is known by a random 16-byte
key (`user://player.key`); the server stores its SHA-256.

RECORD offers a lap; PLACE answers with a status: 0 send the drive, 1 on the
list, 2 not good enough, 3 refused (not a lap of this track, no such list), 4
later (more than 20 laps and drives a minute from one address). After status
0 the client sends the drive in DRIVE parts and gets a second PLACE. At most
five parts are under way at once, one every 20 ms, in both directions.

A drive is the car states of the lap (below, 30 a second, time since the start
of the lap) one after the other, packed with zlib. The server accepts it if
the times run from 0 to the claimed lap time without gaps, the car starts at
the line, passes 16 gates along the lap in order and ends at the line, stays
below 150 m/s and moves no farther than its speed explains, except on the
crane. The tracks with their hashes and gates are in `server/tracks.json`
(written by `tools/board_tracks.gd`, built into the server).

### Shared tracks
A track from the editor (id `custom/<name>`) goes along with the race: the
client sends its name and definition (compact JSON, deflated with zlib) as
TRACK parts right before the OFFER or JOIN (create / quick) that names it.
The server keeps the parts with that room without reading them and sends
them to every other player when they enter the room. That client keeps the track
in memory for this race only (never saved). Parts out of line, more than 16
parts or parts over 1000 bytes drop the upload; an offer without a complete
upload has no track along.

## Car state (36 bytes)

| offset | type | field | scale |
|---|---|---|---|
| 0 | u32 | race time | ms since the drop (0 before) |
| 4 | 3 × i24 | position x, y, z | 1 mm (±8.3 km) |
| 13 | u32 | rotation | smallest three, see below |
| 17 | 3 × i16 | linear velocity | 1 cm/s |
| 23 | 3 × i16 | angular velocity | 1 mrad/s |
| 29 | i8 | steering | road-wheel angle / 45° × 127 |
| 30 | u8 | throttle | × 255 |
| 31 | u8 | brake | × 255 |
| 32 | u8 | flags | bit0 boosting, bit1 reverse, bit2 held (crane), bit3 airborne, bits 4–6 race state, bit7 parachute attached (the server passes it on unread) |
| 33 | u8 | boost units | |
| 34 | u8 | crack | × 255 |
| 35 | u8 | holes | |

Race state: 0 hold, 1 racing, 2 falling, 3 craned, 4 finished, 5 wrecked.

Rotation, smallest three: the component with the largest magnitude is
dropped (its index in bits 30–31) and made positive by negating the whole
quaternion. The other three, in x-y-z-w order, lie in ±1/√2 and are stored as
10 bits each, `round((c / (1/√2) + 1) / 2 × 1023)`, in bits 20–29, 10–19, 0–9.

With the IP/UDP headers a STATE packet of one car is 75 bytes, each further
car adds 37: 2.2 KB/s at 30 Hz for one car, about 10 KB/s for the eight
others of a full race.

## Room flow
1. HELLO → WELCOME (resent every 0.5 s until answered).
2. The menu sends WATCH and gets LOBBY: the open races of the others, oldest
   first, sent again when the list or the player count changes (at most
   twice a second). OFFER puts an own open race in the list; TAKE enters the
   room of one of the list; everybody in the room gets ROOM. A race of two
   starts by itself when the second player comes, a bigger one when its host
   sends GO (from two players on): all get MATCH. In the line-up the computer
   drivers stand in front, the players behind them in an order drawn by the
   server (two players alone: the host first). A TAKE on an offer no longer
   there gets ERROR 4, on a full one ERROR 2. An offer is listed while it
   waits and has a free place. If the host leaves before the start, the
   others get ERROR 5.
   Without the list: JOIN. Quick match pairs two waiting quick-match
   players; create returns ROOM with a 4-letter code; join with that code.
3. All build the race and send READY. The server sends START with a drop
   time 3 s ahead. Who is not ready 20 s after the first one gets ERROR 5 and
   is out.
4. STATE flows between all games. LAP / FINISH / WRECKED / LEAVE go to the
   server, which relays them as OPP to the others. A player silent for 5 s
   counts as departed. If the host departs, HOST names another player, the
   first one still racing; that game drives the computer cars on from where
   they are.
5. RESULT whenever more places are certain: finishers by time (final once
   every car still driving is past that time), then the others by laps and
   time, wrecked and departed cars last. The race ends with the last car, or
   60 s after the last player finished or went out.
