# Stunt Track Racer VR

### [👉 Download Latest Windows Build](https://github.com/Tachy/Stunt-Track-Racer-VR/releases/latest)

![Stunt Track Racer VR - race in a field, crane start, loop, tunnel and track editor](docs/images/stunt_track_racer_vr_800.gif)

[▶ Watch the video (36 s, with sound)](https://vimeo.com/1257669938)

**English** · [Deutsch](README.de.md)

VR stunt racing on elevated tracks without guard rails, built with **Godot 4.7.2** (GDScript, OpenXR, Forward+).
Inspired by *Stunt Car Racer* (Geoff Crammond, MicroStyle, 1989). An independent fan project that contains no data, graphics or code from the original and is not affiliated with its rights holders.
Played with a steering wheel and pedals (tested: "Thrustmaster T80 (USB)" and "Logitech G923", with force feedback on wheels that have a motor); the keyboard works as a fallback.

## Starting

The game starts **either** in VR **or** on the desktop. There is no switching while it runs.

| Mode | Double-click | Command |
|---|---|---|
| **VR** | `Start-VR.cmd` | `"<Godot.exe>" --path "<project folder>"` |
| **Desktop** | `Start-Desktop.cmd` | `"<Godot.exe>" --xr-mode off --path "<project folder>" -- --no-xr` |

The `.cmd` files read the path of the Godot executable from `start.cfg`: copy `start.cfg.example` to `start.cfg` and enter the path of your Godot 4.7 exe there (`start.cfg` stays local, it is not in the repository).

- **VR:** The headset must be on and its OpenXR runtime (e.g. Pimax, SteamVR) running. If it isn't, the game shows a message and quits. It never falls back to desktop silently.
- **Desktop:** OpenXR is not started at all. Hold the right mouse button and drag to look around; F12 resets the view.

You can also open the project in the Godot editor and press F5, which starts in VR. For desktop, enter `--xr-mode off -- --no-xr` under *Project → Project Settings → Editor → Run → Main Run Args*.

**Language:** English by default. Switch to German under *Settings → Language*; the choice is saved.

**On first start:** Menu → *Calibrate wheel*. Then:

| Action | Wheel | Keyboard |
|---|---|---|
| Steer / select in menu | turn the wheel | arrow left/right or up/down |
| Throttle / menu OK | gas pedal | arrow up, Enter |
| Brake, reverse (when stopped) / menu back | brake pedal | arrow down, Esc |
| Boost | assigned button | Space |
| Shift up / down (manual) | assigned shift paddles or lever | R / Q |
| Clutch (manual + clutch) | assigned axis | C |
| Pause | assigned back button | Esc |
| Crane: drop the car | gas | arrow up / Enter |
| **Recenter VR** | optional assigned button | **F12** |
| Screenshot | | F9 |
| FPS display (in front of your eyes) | | F10 |

**Gearbox** (*Settings → Gearbox*): *Automatic*, *Manual* (shift paddles or a shift lever, the clutch works by itself) or *Manual + clutch* (a gear only goes in with the clutch down; the clutch slips, the engine never stalls). The paddles, the shift lever and the clutch axis are assigned there; the lever is an axis of any device, e.g. a T16000M joystick pushed one way to shift up and the other way to shift down; the clutch can be an axis of any connected device, e.g. the third pedal or a T16000M joystick. If a paddle was used for something else, the game asks for a new button. As long as something is not assigned, the car drives with the next simpler mode. The instrument panel shows the gear, red when it is time to shift up, and next to it the revs as a red bar. AI cars always use the automatic, and so does the copy of your car that an online opponent sees and hears.

Notes: F12 only arrives while the Godot window has focus.

**Force feedback** (wheels with a motor, e.g. Logitech G923): the game drives the wheel through the small helper `ffb_helper.exe` next to the game (DirectInput). You feel the tyres' aligning torque (the wheel goes light when the front slides), a heavier wheel at low speed, no force in the air, kicks on landings and impacts, and road bumps; in menus a soft spring centres the wheel. Strength: *Settings → Force feedback* (0 = off). In Logitech G HUB, switch *Centering Spring in Force Feedback Games* off. Wheels without a motor (e.g. Thrustmaster T80) have no centering force from the game: enable *Auto-Center: by the wheel* in the Thrustmaster control panel.

 Enter the rotation range set there under *Settings → Wheel range* (default 900°). Steering is **linear 1:1**: wheel at its stop (±450° at 900°) means road wheels at their stop (*Max. steering angle*, default 32°, a ratio of about 14:1 as in a real car). With a wheel, steering is not reduced at high speed; that only applies to the keyboard.

## View in VR

The base view direction follows the car's heading (yaw) fully. Pitch and roll are followed only by an adjustable share (*View tilt*, default **50 %**), using a **folding rule**:
- Up to ±90° the view follows by that share.
- Beyond that the share decreases again; upside down (loop apex, rollover) the view is level.

At 50 % the view therefore always stays within ±45° of straight ahead, in pitch and roll, without jumps. The headset adds full 6DOF on top. **F12** makes the current head position the eye point in the seat; only yaw and position are taken over, so the horizon never tilts. The value is saved. See `scripts/car/cockpit_math.gd` and `scripts/autoload/xr_manager.gd`.

## Car, physics, lighting

- **Layout like the original:** the cabin sits far back, ahead of it a long nose with an open V engine (supercharger, headers). The big front wheels stand free, with visible double-wishbone suspension and coil springs that compress and extend with the physics. When airborne, the wheels drop lazily.
- **Physics:** Jolt at 120 Hz with interpolation. Raycast suspension per wheel (0.5 m travel), anti-roll bars, slip tyre model. Gravity 9.81 m/s². Everything runs in real time. In the air the car aligns with its flight parabola: the nose points along the velocity vector, the car does not roll, and pitch is limited to ±60° (`air_align_*` in `car_tuning.gd`).
- **Dimensions:** wheelbase 2.9 m, track 1.96 m, wheel diameter 0.84 m front and 0.96 m rear, 900 kg, eye point about 1.75 m above the road. Tracks: 10 m wide, 5–30 m high, curve radii 50–60 m, jumps over 10–30 m, lap lengths 870–1900 m.
- **Lighting:** the sun is a directional light with parallel rays from infinity and casts shadows (can be switched off in the settings). Diffuse sky light keeps shadows bright enough. Flat shading, no specular highlights.
- **Performance** (measured with `--vr-bench`: two eyes at Pimax resolution 5692×4220 and 5194×4220, MSAA 4x, shadows on): about 3.3 ms GPU time per frame for both eyes on an RTX 4090, i.e. a GPU limit of about 300 FPS. 90 Hz needs less than 11.1 ms.

## Content

- **8 tracks**, freely rebuilt (no original data). Div 4: First Flight, Camel Back · Div 3: Mega Ramp, Stone Hopper · Div 2: Big Dipper, The Tower · Div 1: Bridge Run, Ski Flyer
- **Loop and Jump** (example track for the editor, not in the league): a figure eight with an **underpass** at the crossing (the upper branch runs on a bridge deck with thickness, the lower one passes beneath), plus **two loops**, a jump and banked curves. Loops have walls down to the ground up to the vertical tangent; the overhead part is a curved road slab.
- **Corkscrew** (editor piece, key `K`): the road turns once around itself, 12 m high and 80 to 160 m long; you come out in the same direction, 40 m to the side. Speed holds the car on the road upside down: the longer the corkscrew, the faster you have to be.
- **Grand Tour** (example track for the editor, not in the league, 3.7 km): every element on one lap - camel humps, two jumps, a pit, the drawbridge, a loop and a 400 m **tunnel** with a banked S-bend that runs 17 m under the start straight. A tunnel forms wherever the road dips below the ground: first an open cut with retaining walls, then a portal and a lit rectangular tube that turns and banks with the road. Around loops and corkscrews below the ground the tunnel goes on with the road; where they reach out of the ground they stand in an open pit that follows their outline.
- **Elevated tracks without guard rails.** If you fall off, the **crane** puts you back. The race also starts from the crane ("DROP START").
- **Damage:** a crack runs along the roll bar, heavy hits punch holes. Holes stay for the whole season and amplify further damage. When the crack is full, the car is wrecked.
- **Boost**, limited per race. 3 laps, 1 against 1, or in singleplayer against a field of up to 8. Opponent AI with 11 drivers and their habits (pushing, blocking, edge riding, wheelies). They keep the boost their jumps need for all laps and spend the rest at the start and early on the long straights. They time their arrival at a drawbridge when a little lifting or hurrying finds it down.
- **A field of up to 8 opponents** (*Singleplayer → Opponents*): all start together from cranes in rows of two, you in the last row. The drivers watch every car around them, pass where there is room, and open their gaps before jumps and loops. The dashboard shows your place and the gap to the car ahead; at the end there is a ranking. On a short start straight fewer cars fit, the menu says how many.
- **Best laps, ghost and medals:** your best lap on each track is kept, from every kind of race. In singleplayer without an opponent it drives along as a see-through car, and the dashboard shows the gap to it (*Ghost: Off* switches it off). Gold means being as fast as the computer's best lap, silver 5 % and bronze 15 % slower. For tracks you build, the computer drives its laps invisibly in the background the first time you pick them in the singleplayer menu (10 seconds to a minute, depending on the length). Changing a track's layout resets its best lap, renaming it does not.
- **Updates:** at its start the game asks the race server which version is needed. An older game only shows that it has to be updated, with a button for the download page, and ends. Without an answer (offline) it can be played.
- **Online leaderboards:** *Singleplayer → Leaderboard* shows the best laps of all players on each built-in track (\* = driven without the pitch assist). Choose one to race its ghost. The game asks once before it sends your name, best laps and drives to the server; *Multiplayer → Settings* switches that off and deletes your laps from the server.
- **League** with 4 divisions of 3 drivers, promotion and relegation. Everyone drives the same car.
- **Four-speed automatic:** the force at the wheels is the engine torque times the gear ratio (about 220 kW, 505 Nm; gears last to 60, 100 and 154 km/h). It revs each gear out at full throttle, kicks down when you ask for more, shifts up early when cruising; the drive is interrupted while it shifts. Same for all cars.
- Engine sound from a physical model of an open V8 (cross-plane firing order, eight short exhaust stubs, audible gear changes); it is computed once at the first start, which takes a few seconds. Procedural effects, retro pixel font, UI in English and German. No external assets needed.

## Online (2 to 9 cars)

Two to nine cars race each other over the internet, players and computer drivers mixed, through a small server (`server/`, Go, a few MB, no physics). Each game simulates its own car and sends its state 30 times a second (about 2.2 KB/s per car); the others' cars are full physical copies pulled toward the received state. The computer cars are driven by the game of the host, the player who offered the race; if the host leaves, another player's game drives them on. The server sets the line-up and the common drop time and decides the order. Protocol: `docs/net-protocol.md`.

- Name, car colour and server address are set in the MULTIPLAYER menu (typed on the keyboard, or letter by letter with the wheel). The address is `host` or `host:port`; the port defaults to 27015. The server itself needs no configuration.
- **Finding each other:** the game signs in to the server when it starts and tells you in the menus, in the editor and while you race the computer when a player comes online or offers a race. *Multiplayer → Settings → Online notices: Off* signs in only in the MULTIPLAYER menu.
- **Who is online:** the main menu and the dashboard (a small figure between the lap times) show how many others are online, yellow while one of them offers a race. *Multiplayer → Who is online* lists them with what they are doing; choose one who offers a race to join it.
- **Your name:** the game asks for it at the first start. Without one the others see you as `PLAYER` with a number.
- Run the server: `go run ./server -v` (in `server/`), or `docker build -t stunt-racer-server server/` and `docker run -d -p 27015:27015/udp stunt-racer-server`, or the systemd unit in `server/deploy/`. Only UDP port 27015 needs to be open. Step by step: `docs/server-install.md`.
- **Offering a race:** choose the track, the number of cars and whether computer drivers take the free places. The others find it under *Open races* with the places taken (`3/9`) and wait in the room; the host starts once at least one other player is there. A race of two starts by itself. Who finishes sees the ranking fill up and may leave.
- Test without the menu: `-- --track=camel_back --online=127.0.0.1:27015 --name=ANN --autopilot` in two instances (no `--fixed-fps`: the network needs real time). `-sim-latency 80ms -sim-loss 0.03` on the server simulates a bad line; `go test ./...` in `server/` tests the server. A field: `--offer --cars=9 --players=3` in the first (starts with three players; `--no-computers` leaves the free places empty), `--take` in the others.

## Development / tests

```
set G="<path>\Godot_v4.7.2-stable_win64_console.exe"
%G% --headless --xr-mode off --path . --import
%G% --headless --xr-mode off --path . --script res://tests/run_tests.gd
%G% --headless --xr-mode off --fixed-fps 120 --path . -- --track=ski_flyer --opponent=5 --autopilot --debug --quit-after=200
```

Medal times of the built-in tracks: after changing one (or the driving physics), run `%G% --headless --xr-mode off --path . --script res://tools/medal_times.gd` (a test fails until then if a track changed). The server checks leaderboard laps against the same tracks: run `res://tools/board_tracks.gd` the same way, then deploy the server; the lists of the changed track start anew.

Command line options go after `--`, see `scripts/main.gd`: `--track=<id>`, `--opponent=<0..10>`, `--opponents=<n>` (a field; `--seed=<n>`: another draw), `--autopilot`, `--no-xr`, `--menu=<screen>`, `--joydump`, `--debug`, `--chase` (camera behind the car), `--fps`, `--vr-bench`, `--render-scale=<x>`, `--screenshot=<s>`, `--quit-after=<s>`, `--lang=<en|de>`, `--online=<host[:port]>`, `--name=<name>`, `--car-photos`.

Handling is tuned centrally in `scripts/car/car_tuning.gd`, tracks live in `scripts/track/track_library.gd`. UI texts are English keys in the code (`Lang.t("...")`); the German table is in `scripts/core/lang.gd`, and a test checks that every key has a translation.

User data is stored in `%APPDATA%\Stunt Track Racer VR\`: `settings.cfg`, `input.cfg`, `save.json`, `tracks\`, `logs\`, `screenshots\`.

## License and origin

- Code, tracks, 3D models (procedurally generated), sounds (synthesized) and pixel font: own work, **MIT license** (see `LICENSE`).
- `icon.svg` is the default Godot icon (Godot Engine, CC BY 4.0) and can be replaced.
- `openxr_action_map.tres` is Godot's default OpenXR action map.
- The game idea and mechanics are inspired by *Stunt Car Racer* (1989). No data, graphics, sounds or code of the original are used.

## How it was made

The game was developed in dialogue with an AI assistant (Claude Code): research on the original, architecture, all GDScript code, track designs (with a small Python solver for closed circuits) and tests. Verification used automated tests (`tests/run_tests.gd`), simulated headless races (autopilot against AI) and screenshots. The actual driving feel in VR and with the wheel was judged by the human.

## Support

The game is free and stays open source. If you enjoy it, you can support its development voluntarily via [GitHub Sponsors](https://github.com/sponsors/Tachy) or [Ko-fi](https://ko-fi.com/tachyAI) - one-off or monthly, without any perks in return. Thank you!
