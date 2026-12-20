# Online field: humans and computer drivers mixed - design

**Why:** racing friends in a full field, also when only two or three of them
are online. Builds on the field of computer opponents (`Rival`, `StartGrid`,
`Standings`, `Traffic`).

## Approaches

- **The host drives all computer cars** (picked by the user): its game sends
  their states along with its own, the server spreads them. The drivers see
  each other without delay, so passing and lining up work as offline.
- Computer cars shared among the players: spreads load and risk, but drivers
  from different games see each other late, and every departure needs a new
  distribution.
- Ruled out: the server drives (it has no physics); every game drives them
  itself (everybody would see another race).

## Before the race

- OFFER A RACE gets two settings: **cars** (2 to 9) and **computer fills free
  places** (yes / no). The list shows `name  track  3/9`.
- Others join from the list and wait in the room. The room lists its players.
- The host starts whenever at least one other player is there. A race of 2
  starts by itself when the second one joins, as today.
- A player who joins gets the track along, as today. The room closes when the
  host leaves before the start.
- Tracks with a short start have room for fewer cars: the host's game limits
  the choice.
- Grid: computer drivers in front, the humans behind them in drawn order. The
  server sends it, so that all games build the same one.

## In the race

- All cranes lift at the server's time and drop together. A player whose game
  is not ready 20 s after the first one is left out.
- Every game sends the cars it drives 30 times a second in one packet. The
  server accepts a car only from the game that drives it.
- **The host leaves or drops out:** the server names the next player, whose
  game goes on driving the computer cars from where they are. It already has
  them as complete cars.
- Place, gap and messages as offline. Contact with cars of other games works
  as one against one today.
- **End:** the server keeps the order: finishers by time, then by progress,
  wrecked and departed cars last. Who has finished sees the ranking, which
  fills up while the others are still driving, and may leave without ending
  their race. The race closes 60 s after the last human has finished or
  wrecked, or at once when all humans are gone.
- No ghost. Best laps and medals count as in online races today.

## Protocol 5

- Rooms have up to 9 places; every event about a car names its place.
- STATE: a list of {place, the 36 byte state of today}. The host's upload with
  7 computer cars: about 9 KB/s.
- New: who is in the room, start by the host, the line-up (place, name,
  colour, computer driver or human), the new host, the final order.
- The server refuses games with another protocol version and says so, as
  today: server and game must be released together.

## Not included

Joining a running race, spectators, chat, teams, league online.

## Tests

Server (Go): filling a room, starting, line-up, states only from the right
game, new host, order, players not ready, timeouts. Codec: golden files on both
sides. Local races with 2, 3 and 4 games on one machine: 2 without computer
cars as before, 3 humans and 6 computer drivers, the host leaving in the middle
of a race, packet loss and delay (`-sim-loss`, `-sim-latency`). Goal: at 80 ms
delay the cars of the others are off by less than 1 m on average. By hand: a
race between two real connections (the user).
