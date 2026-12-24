# Stunt Track Racer VR

### [👉 Download Latest Windows Build](https://github.com/Tachy/Stunt-Track-Racer-VR/releases/latest)

![Stunt Track Racer VR - Rennen im Feld, Kranstart, Looping, Tunnel und Strecken-Editor](docs/images/stunt_track_racer_vr_800.gif)

[▶ Video ansehen (36 s, mit Ton)](https://vimeo.com/1257669938)

[English](README.md) · **Deutsch**

VR-Stuntrennen auf erhöhten Strecken ohne Leitplanken für **Godot 4.7.2** (GDScript, OpenXR, Forward+).
Inspiriert von *Stunt Car Racer* (Geoff Crammond, MicroStyle, 1989). Ein eigenständiges Fanprojekt ohne Daten, Grafiken oder Code des Originals; nicht verbunden mit den Rechteinhabern.
Gesteuert wird mit einem Lenkrad samt Pedalen (getestet: „Thrustmaster T80 (USB)“ und „Logitech G923“, mit Force Feedback bei Lenkrädern mit Motor), Fallback ist die Tastatur.

## Starten

Das Spiel startet **entweder** in VR **oder** auf dem Desktop. Während des Spiels lässt sich nicht umschalten.

| Modus | Doppelklick | Befehl |
|---|---|---|
| **VR** | `Start-VR.cmd` | `"<Godot.exe>" --path "<Projektordner>"` |
| **Desktop** | `Start-Desktop.cmd` | `"<Godot.exe>" --xr-mode off --path "<Projektordner>" -- --no-xr` |

Die `.cmd`-Dateien lesen den Pfad der Godot-Exe aus `start.cfg`: Kopiere `start.cfg.example` nach `start.cfg` und trage dort den Pfad deiner Godot-4.7-Exe ein (`start.cfg` bleibt lokal, es liegt nicht im Repository).

- **VR:** Das Headset muss eingeschaltet und seine OpenXR-Software (z. B. Pimax, SteamVR) gestartet sein. Sonst erscheint ein Hinweis, und das Spiel beendet sich. Es gibt keinen stillen Wechsel auf den Desktop.
- **Desktop:** OpenXR wird gar nicht gestartet. Mit gedrückter rechter Maustaste und Ziehen sieht man sich um, F12 setzt den Blick zurück.

Alternativ: Projekt im Godot-Editor öffnen und F5 drücken. Das startet in VR. Für Desktop trägst du unter *Projekt → Projekteinstellungen → Editor → Run → Main Run Args* den Wert `--xr-mode off -- --no-xr` ein.

**Sprache:** Englisch ist Standard. Deutsch stellst du unter *Settings → Language* ein, die Wahl wird gespeichert.

**Beim ersten Start:** Menü → *Lenkrad kalibrieren*. Danach:

| Aktion | Lenkrad | Tastatur |
|---|---|---|
| Lenken / Menü wählen | Lenkrad drehen | Pfeil links/rechts bzw. hoch/runter |
| Gas / Menü OK | Gaspedal | Pfeil hoch, Enter |
| Bremse, Rückwärts (im Stand) / Menü zurück | Bremspedal | Pfeil runter, Esc |
| Boost | belegte Taste | Leertaste |
| Hoch-/Runterschalten (manuell) | belegte Schaltwippen oder Schalthebel | R / Q |
| Kupplung (manuell + Kupplung) | belegte Achse | C |
| Pause | belegte Zurück-Taste | Esc |
| Kran: Auto absetzen | Gas | Pfeil hoch / Enter |
| **VR zentrieren** | optional belegte Taste | **F12** |
| Screenshot | | F9 |
| FPS-Anzeige (vor dem Auge) | | F10 |

Hinweis: F12 kommt nur an, wenn das Godot-Fenster den Fokus hat.

**Schaltung** (*Einstellungen → Schaltung*): *Automatik*, *Manuell* (Schaltwippen oder Schalthebel, die Kupplung arbeitet von selbst) oder *Manuell + Kupplung* (ein Gang geht nur mit getretener Kupplung hinein; die Kupplung schleift, der Motor geht nie aus). Schaltwippen, Schalthebel und Kupplungsachse werden dort belegt; der Schalthebel ist eine Achse eines beliebigen Geräts, z. B. ein T16000M-Joystick: in eine Richtung gedrückt schaltet er hoch, in die andere runter; die Kupplung kann eine Achse jedes angeschlossenen Geräts sein, z. B. das dritte Pedal oder ein T16000M-Joystick. Lag auf einer Wippe schon etwas anderes, fragt das Spiel dafür nach einer neuen Taste. Solange etwas nicht belegt ist, fährt das Auto mit dem nächsteinfacheren Modus. Die Instrumententafel zeigt den Gang, rot, wenn es Zeit zum Hochschalten ist, und rechts daneben die Drehzahl als roten Balken. KI-Autos fahren immer mit Automatik, ebenso die Kopie deines Autos, die ein Online-Gegner sieht und hört.

**Force Feedback** (Lenkräder mit Motor, z. B. Logitech G923): Das Spiel steuert das Lenkrad über das kleine Hilfsprogramm `ffb_helper.exe` neben dem Spiel (DirectInput). Zu spüren sind das Rückstellmoment der Reifen (das Lenkrad wird leicht, wenn die Vorderachse rutscht), ein schwereres Lenkrad bei wenig Tempo, keine Kraft in der Luft, Stöße bei Landungen und Aufprallen sowie Fahrbahnunebenheiten. Im Menü zentriert eine sanfte Feder das Lenkrad. Stärke: *Einstellungen → Force Feedback* (0 = aus). In Logitech G HUB sollte *Zentrierfeder in Force-Feedback-Spielen* aus sein. Lenkräder ohne Motor (z. B. Thrustmaster T80) bekommen vom Spiel keine Rückstellkraft: In der Thrustmaster-Systemsteuerung sollte *Auto-Center: by the wheel* aktiv sein.

 Den dort eingestellten Lenkwinkel trägst du in den Einstellungen unter *Lenkradbereich* ein (Standard 900°). Die Lenkung ist **linear 1:1**: Lenkrad am Anschlag (bei 900° also ±450°) bedeutet Räder am Anschlag (*Max. Radeinschlag*, Standard 32°, ergibt eine Übersetzung von etwa 14:1 wie im echten Auto). Mit dem Lenkrad wird der Einschlag bei hohem Tempo nicht künstlich reduziert, das gilt nur für die Tastatur.

## Blickführung in VR

Die Grundblickrichtung folgt der Fahrtrichtung (Gieren) vollständig. Nicken und Rollen folgt sie nur zu einem einstellbaren Anteil (*Blick-Neigung*, Standard **50 %**), mit einer **Faltungsregel**:
- Bis ±90° folgt der Blick dem Anteil.
- Darüber nimmt der Anteil wieder ab. Über Kopf (Looping-Scheitel, Überschlag) ist der Blick waagerecht.

Bei 50 % bleibt der Blick so immer innerhalb von ±45° zur Geradeaussicht, in Nick- und Rollrichtung, ohne Sprünge. Darauf setzt die Brille mit vollem 6DOF auf. **F12** macht die aktuelle Kopfposition zum Augpunkt im Sitz. Dabei werden nur Gierwinkel und Position übernommen, damit der Horizont nie schief steht. Der Wert wird gespeichert. Siehe `scripts/car/cockpit_math.gd` und `scripts/autoload/xr_manager.gd`.

## Fahrzeug, Physik, Licht

- **Aufbau wie im Original:** Die Kabine sitzt weit hinten. Davor liegt eine lange Nase mit offenem V-Motor (Kompressor, Krümmer). Die großen Vorderräder stehen frei, mit sichtbarer Doppelquerlenker-Aufhängung und Schraubenfedern, die mit der Physik ein- und ausfedern. Beim Abheben senken sich die Räder träge aus.
- **Physik:** Jolt mit 120 Hz und Interpolation. Raycast-Federbeine pro Rad (Federweg 0,5 m), Querstabilisatoren, Schlupf-Reifenmodell. Gravitation 9,81 m/s². Alle Zeiten laufen in Echtzeit. In der Luft richtet sich das Auto entlang der Flugparabel aus: Die Nase zeigt in Richtung des Geschwindigkeitsvektors, das Auto rollt nicht, und die Neigung ist auf ±60° begrenzt (Parameter `air_align_*` in `car_tuning.gd`).
- **Maße:** Radstand 2,9 m, Spur 1,96 m, Raddurchmesser vorn 0,84 m und hinten 0,96 m, 900 kg, Augpunkt etwa 1,75 m über der Fahrbahn. Strecken: 10 m breit, 5–30 m hoch, Kurvenradien 50–60 m, Sprünge über 10–30 m, Rundenlängen 870–1900 m.
- **Licht:** Die Sonne ist ein gerichtetes Licht mit parallelen Strahlen aus unendlicher Entfernung und wirft Schatten (in den Einstellungen abschaltbar). Diffuses Himmelslicht hält den Schatten hell genug. Flat-Shading, keine Glanzlichter.
- **Leistung** (gemessen mit `--vr-bench`: zwei Augen in Pimax-Auflösung 5692×4220 und 5194×4220, MSAA 4x, Schatten an): etwa 3,3 ms GPU-Zeit pro Frame für beide Augen auf der RTX 4090, also etwa 300 FPS GPU-Limit. 90 Hz brauchen weniger als 11,1 ms.

## Spielinhalt

- **Loop and Jump** (Beispielstrecke für den Editor, nicht in der Liga): eine Acht mit **Unterführung** an der Kreuzung (der obere Ast läuft auf einem Brückendeck mit Dicke, der untere fährt darunter durch), dazu **zwei Loopings**, ein Sprung und Steilkurven. Loopings sind bis zur senkrechten Tangente mit Mauer bis zum Boden gebaut, im Überkopf-Teil als gebogene Fahrbahnplatte.

- **8 Strecken**, frei nachgebaut (keine Originaldaten). Div 4: First Flight, Camel Back · Div 3: Mega Ramp, Stone Hopper · Div 2: Big Dipper, The Tower · Div 1: Bridge Run, Ski Flyer
- **Korkenzieher** (Bauteil im Editor, Taste `K`): Die Fahrbahn dreht sich einmal um sich selbst, 12 m hoch und 80 bis 160 m lang; du kommst in derselben Richtung heraus, 40 m seitlich versetzt. Über Kopf hält dich das Tempo auf der Straße: Je länger der Korkenzieher, desto schneller musst du sein.
- **Grand Tour** (Beispielstrecke für den Editor, nicht in der Liga, 3,7 km): alle Elemente in einer Runde – Kamelbuckel, zwei Sprünge, eine Grube, die Zugbrücke, ein Looping und ein 400 m langer **Tunnel** mit überhöhter S-Kurve, der 17 m unter der Startgeraden durchführt. Ein Tunnel entsteht überall, wo die Fahrbahn unter den Boden abtaucht: zuerst ein offener Einschnitt mit Stützmauern, dann ein Portal und eine beleuchtete rechteckige Röhre, die Kurven und Querneigung mitmacht.
- **Erhöhte Strecken ohne Leitplanken.** Wer herunterfällt, wird vom **Kran** zurückgesetzt. Auch der Start erfolgt am Kran („DROP START“).
- **Schaden:** Ein Riss wandert über den Überrollbügel, schwere Treffer schlagen Löcher. Die Löcher bleiben die ganze Saison und verstärken weiteren Schaden. Ist der Riss voll, ist der Wagen Schrott.
- **Boost**, begrenzt pro Rennen. 3 Runden, 1 gegen 1. Gegner-KI mit 11 Fahrern und deren Eigenheiten (drängeln, blockieren, am Rand fahren, Wheelies). Sie halten den Boost für ihre Sprünge in allen Runden zurück und setzen den Rest beim Start und am Anfang langer Geraden ein. Die Ankunft an einer Zugbrücke passen sie ab, wenn etwas Lupfen oder Beeilen reicht, damit sie unten ist.
- **Bestzeiten, Geist und Medaillen:** Deine beste Runde auf jeder Strecke wird gespeichert, egal in welcher Art Rennen. Im Singleplayer ohne Gegner fährt sie als durchsichtiges Auto mit, und das Armaturenbrett zeigt den Abstand dazu (*Geist: Aus* schaltet es ab). Gold heißt: so schnell wie die beste Runde des Computers, Silber 5 % und Bronze 15 % langsamer. Für selbst gebaute Strecken fährt der Computer seine Runden unsichtbar im Hintergrund, sobald du sie das erste Mal im Singleplayer auswählst (je nach Länge 10 Sekunden bis eine Minute). Wer den Verlauf einer Strecke ändert, setzt ihre Bestzeit zurück, Umbenennen nicht.
- **Liga** mit 4 Divisionen à 3 Fahrer, Auf- und Abstieg. Alle fahren das gleiche Auto.
- **Viergang-Automatik:** Die Kraft an den Rädern ist Motormoment mal Übersetzung (etwa 220 kW, 505 Nm; die Gänge reichen bis 60, 100 und 154 km/h). Sie dreht bei Vollgas die Gänge aus, schaltet bei mehr Gas zurück (Kickdown) und beim Dahinrollen früh hoch; beim Schalten ist der Schub kurz unterbrochen. Gilt für alle Autos.
- Motorsound aus einem physikalischen Modell eines offenen V8 (Crossplane-Zündfolge, acht kurze Auspuffstutzen, hörbare Gangwechsel); er wird beim ersten Start einmalig in wenigen Sekunden berechnet. Prozedurale Effekte, Retro-Pixelschrift. Oberfläche auf Englisch und Deutsch. Es werden keine externen Assets benötigt.

## Online (1 gegen 1)

Zwei Spieler fahren über das Internet gegeneinander, verbunden über einen kleinen Server (`server/`, Go, wenige MB, keine Physik). Jedes Spiel rechnet sein eigenes Auto und sendet dessen Zustand 30-mal pro Sekunde (36 Byte pro Paket, etwa 2,2 KB/s). Das Gegnerauto ist eine vollwertige physikalische Kopie, die zum empfangenen Zustand gezogen wird. Der Server bringt die nächsten zwei suchenden Spieler zusammen, legt den gemeinsamen Drop-Zeitpunkt fest und entscheidet über den Sieg. Protokoll: `docs/net-protocol.md`.

- Name, Autofarbe und Serveradresse werden im MULTIPLAYER-Menü eingetragen (über die Tastatur oder Zeichen für Zeichen mit dem Lenkrad). Die Adresse ist `host` oder `host:port`; ohne Port gilt 27015. Der Server selbst braucht keine Konfiguration.
- **Sich finden:** Das Spiel meldet sich beim Start beim Server an und zeigt in den Menüs, im Editor und beim Fahren gegen den Computer an, wenn ein Spieler online kommt oder ein Rennen anbietet. Mit *Multiplayer → Einstellungen → Online-Meldungen: Aus* meldet es sich erst im MULTIPLAYER-Menü an.
- **Wer ist online:** Hauptmenü und Armaturenbrett (kleine Figur zwischen den Rundenzeiten) zeigen, wie viele andere online sind, gelb, solange jemand ein Rennen anbietet. *Multiplayer → Wer ist online* listet sie auf und zeigt, was sie gerade machen. Wer ein Rennen anbietet, lässt sich dort auswählen, um beizutreten.
- **Dein Name:** Das Spiel fragt beim ersten Start danach. Ohne Namen sehen dich die anderen als `PLAYER` mit einer Nummer.
- Server starten: `go run ./server -v` (in `server/`), oder `docker build -t stunt-racer-server server/` und `docker run -d -p 27015:27015/udp stunt-racer-server`, oder die systemd-Unit in `server/deploy/`. Es muss nur UDP-Port 27015 offen sein. Schritt für Schritt: `docs/server-install.de.md`.
- Test ohne Menü: `-- --track=camel_back --online=127.0.0.1:27015 --name=ANN --autopilot` in zwei Instanzen (ohne `--fixed-fps`, weil das Netz Echtzeit braucht). Mit `-sim-latency 80ms -sim-loss 0.03` simuliert der Server eine schlechte Leitung; `go test ./...` in `server/` testet den Server.

## Entwicklung / Tests

```
set G="<Pfad>\Godot_v4.7.2-stable_win64_console.exe"
%G% --headless --xr-mode off --path . --import
%G% --headless --xr-mode off --path . --script res://tests/run_tests.gd
%G% --headless --xr-mode off --fixed-fps 120 --path . -- --track=ski_flyer --opponent=5 --autopilot --debug --quit-after=200
```

Medaillenzeiten der mitgelieferten Strecken: Nach einer Änderung an einer Strecke (oder an der Fahrphysik) `%G% --headless --xr-mode off --path . --script res://tools/medal_times.gd` ausführen (hat sich eine Strecke geändert, schlägt bis dahin ein Test fehl).

Kommandozeilen-Optionen stehen nach `--`, siehe `scripts/main.gd`: `--track=<id>`, `--opponent=<0..10>`, `--autopilot`, `--no-xr`, `--menu=<screen>`, `--joydump`, `--debug`, `--chase` (Kamera hinter dem Auto), `--fps`, `--vr-bench`, `--render-scale=<x>`, `--screenshot=<s>`, `--quit-after=<s>`, `--lang=<en|de>`, `--online=<host[:port]>`, `--name=<name>`, `--car-photos`.

Das Fahrverhalten wird zentral in `scripts/car/car_tuning.gd` eingestellt, die Strecken in `scripts/track/track_library.gd`.

Benutzerdaten liegen unter `%APPDATA%\Stunt Track Racer VR\`: `settings.cfg`, `input.cfg`, `save.json`, `tracks\`, `logs\`, `screenshots\`.

## Lizenz und Herkunft

- Code, Strecken, 3D-Modelle (prozedural erzeugt), Sounds (synthetisiert) und Pixelschrift: eigene Arbeit, **MIT-Lizenz** (siehe `LICENSE`).
- `icon.svg` ist das Godot-Standardsymbol (Godot Engine, CC BY 4.0) und kann durch ein eigenes ersetzt werden.
- `openxr_action_map.tres` ist Godots Standard-Aktionsbelegung für OpenXR.
- Spielidee und Mechaniken sind von *Stunt Car Racer* (1989) inspiriert. Es werden keine Daten, Grafiken, Sounds oder Code des Originals verwendet.

## Entstehung

Das Spiel ist im Dialog mit einem KI-Assistenten (Claude Code) entstanden: Recherche zum Original, Architektur, gesamter GDScript-Code, Streckenentwürfe (mit einem kleinen Python-Löser für geschlossene Rundkurse) und Tests. Geprüft wurde mit automatischen Tests (`tests/run_tests.gd`), simulierten Rennen im Headless-Modus (Autopilot gegen KI) und Screenshots. Das eigentliche Fahrgefühl in VR und mit Lenkrad wurde vom Menschen beurteilt.

## Unterstützen

Das Spiel ist kostenlos und bleibt Open Source. Wenn es dir gefällt, kannst du die Entwicklung freiwillig über [GitHub Sponsors](https://github.com/sponsors/Tachy) oder [Ko-fi](https://ko-fi.com/tachyAI) unterstützen – einmalig oder monatlich, ohne Gegenleistung. Danke!
