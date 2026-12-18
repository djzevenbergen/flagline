# Flagline

2D side-scrolling capture the flag with momentum platforming. Teams of up to 3, generated or
player-built levels, online play with voice chat, and bots that fill empty slots. Built with Godot
4.7 (GDScript, Compatibility renderer), so one project exports to Windows, macOS, Linux, iOS,
Android and the browser.

## Download and play

Get the latest build from the
[Releases page](https://github.com/djzevenbergen/flagline/releases/latest). No install, no Godot needed.

**Windows (PC)**

1. Download `Flagline-windows.zip`.
2. Right-click it, choose **Extract All**, and open the extracted folder.
3. Double-click `Flagline.exe`.
4. The build isn't code-signed, so Windows may show "Windows protected your PC". Click
   **More info**, then **Run anyway**. You only need to do this once.
5. The first time you host or join an online game, Windows Firewall may ask about network
   access. Allow it on private networks.

A controller (Xbox, PlayStation or most others) works as soon as it's plugged in or paired.

**Mac**

1. Download `Flagline-mac.zip` and double-click it to unzip.
2. Drag `Flagline.app` to Applications (optional), then open it.
3. The app isn't notarized, so macOS blocks the first open. Go to **System Settings > Privacy &
   Security**, scroll down, and click **Open Anyway** next to the Flagline message. (On older
   macOS: right-click the app, choose **Open**, then **Open** again.)

**Playing together online**

- **Online rooms:** whoever runs the room server (see [server/README.md](server/README.md)) puts its
  address in **Settings > Game server**, clicks **Create online room**, and shares the code or the
  invite link. Friends paste the link (or type the code, if they've set the same game server)
  into **Join**. No ports to open. First-test checklist: [docs/ONLINE-ROOMS-TEST.md](docs/ONLINE-ROOMS-TEST.md).
- **Same Wi-Fi or home network:** click **Host on this network** and others join with the LAN
  address shown in the lobby, e.g. `192.168.1.20`.
- **Hosting directly over the internet:** the host's router must forward port **9080 (TCP)**,
  and friends join with the host's public IP.

## Play from source

```sh
./run.sh           # imports new art/audio, then opens the main menu
```

Needs Godot 4.7 on your PATH as `godot`.

| Action | Keyboard | Gamepad | Touch |
|---|---|---|---|
| Move | A/D or arrows | left stick / d-pad | < > |
| Jump (hold for height, against a wall to wall-jump) | Space / W / Up | A | JUMP |
| Dash (homes toward your lock target) | K / Shift | LB | DASH |
| Lock-on (hold) | L | RT | LOCK |
| Ability (Ultra mode) | Left click (or E) | RB | ABIL |
| Aim (grapple, blink, hologram) | Mouse | Right stick | |
| Push to talk | V | LT | |
| Voice channel Team / All | B | d-pad up | |
| Menu | Esc | Start | |
| New map (offline) | R | Select | |
| Change character (Ultra) | C | d-pad down | |
| Menus: move / select / back | mouse | d-pad or left stick / A / B | tap |

Menus work fully with a controller: the first button press highlights a button, and the in-game
hints switch to controller buttons while you use one. (The level editor still needs a mouse.)

The gamepad column is the default "Shoulders" layout. Settings > Controller buttons lets you
switch to "Face buttons" (X dash, Y ability, RB lock-on, LB talk) or rebind each action: select
it, then press the button you want. If that button was taken, the two actions swap. Moving,
aiming and Start (pause) are fixed. The layout is saved in `user://settings.cfg`.

## Rules

- Grab the enemy flag and carry it across the center line onto your half to score.
- Touch an enemy while they're on **your** half to tag them. They respawn at their base after 2s,
  and a flag they were carrying goes home.
- Holding L locks onto the nearest enemy on your screen. The camera frames you both and your dash
  homes in on them.

## Online

- **Rooms:** Create online room (needs a room server, see [server/README.md](server/README.md))
  gives a code and an invite link; friends type the code or paste the link into Join.
- **Host:** Main menu, then Host on this network. The lobby lists the LAN addresses to share. Port
  9080 (TCP) must be reachable for players outside your network.
- **Join:** type a room code, paste an invite link, or type the host's address (`192.168.1.20`, `host:9080` or a `ws://` / `wss://` URL).
- **Dedicated server:** `godot --headless --path . -- --server --port=9080`. The first player to
  join becomes the lobby leader.
- The lobby leader picks team size (1v1 to 3v3), score to win, map (random, seed, a preset, or one
  of their saved custom levels), minimap (off by default online) and proximity voice. Bots fill
  empty slots. If someone leaves mid-match, a bot takes over their player.
- Voice: push to talk (V) or open mic, set in Settings. Your team always hears you, wherever they
  are. B switches between "Team only" and "Team + enemies". With proximity voice on, enemies hear
  you only when they're close (about 15 tiles). The server decides who hears what.
- Browser builds can join but not host. They need HTTPS for the microphone, and then the server
  needs `wss://` (TLS in front of it).

## Level editor

Paint with the left mouse button, erase with the right, pan with the middle button or WASD, zoom
with the wheel. Mirror (on by default) keeps both halves identical. The Flag and Spawn tools place
team markers, and the Water tool paints pools (water slows running, jumping and falling).
The Look list picks the map's colours and textures. Check reports whether every spawn can reach the
enemy flag and get back. Levels are saved to `user://levels/*.json` and appear in the Map list for
offline and online matches.

The Load list also has the preset maps. When running from the project folder, "Save preset"
writes an edited preset back to `maps/<id>.json`.

## Maps

- **Preset maps** (`maps/*.json`): one home map per character, each with its own look. Story
  stages are played on the boss's map (the first opponent; Rival stages use your character's
  map), so a boss always has the same map. Presets are also in the Map list for offline and online
  matches. Prism Rift (Blink), Bastion (Warden), Fogmarsh (Smoke, water), Signal Grid (Phantom),
  Sheer Cliffs (Climber, tall walls), Foundry (Grappler), Treetops (Leaper, raised flags).
- **Generated maps** now vary more: raised or moved flags, tall walls with zigzag step ledges,
  water pools, and tunnels: under (a corridor below a raised stretch of floor, entered by shafts,
  sometimes flooded), through (a big wall with a corridor at the bottom and ledges to go over), and
  over (a covered passage high up, sometimes one long tube across the middle). Bastion has a
  through-wall, Fogmarsh a flooded under-tunnel, Foundry an under-tunnel, Signal Grid high passages. Generator styles are in `scripts/game/level_generator.gd`; preset styles and seeds
  are in `scripts/game/map_presets.gd`.
- Regenerate preset files: `godot --headless -s tools/make_maps.gd -- --force`. This overwrites
  hand edits, so leave off `--force` to only fill in missing ones.
- **Minimap:** a setting chosen before the match (match setup, the online lobby, or the story
  menu). It's on by default offline and off by default online. It can't be changed during a match.
- **Exporting:** preset maps are plain JSON, so each export preset includes `maps/*.json` in
  "Filters to export non-resource files" (already set in `export_presets.cfg`).

## Leaderboard

Story clears are timed (the clock in the top left runs from "Go!" to the winning capture). The
top 10 times per character, difficulty and stage are kept in `user://leaderboard.json` and shown
in the story menu and after a win. Entries carry the game version, map and minimap setting so
they can be uploaded to an online leaderboard later (`scripts/core/leaderboard.gd`).

## Making a release

```sh
tools/release.sh   # builds export/Flagline-windows.zip and export/Flagline-mac.zip
gh release create v0.1.1 export/Flagline-windows.zip export/Flagline-mac.zip --title "Flagline 0.1.1"
```

Needs the Godot export templates (Godot editor: Editor > Manage Export Templates). Bump
`application/version` in `export_presets.cfg` to match.

## Testing

```sh
godot --headless --import                       # after adding a new class_name script
godot --headless res://tools/selftest.tscn      # logic checks (codec, level format, validation, rosters)
godot --headless --fixed-fps 60 -- --sim=300 --seed=3          # offline bots-only match
godot --headless -s tools/dump_level.gd -- --seed=3             # ASCII map

# Online, all headless: dedicated server + two bot-driven clients with a test voice tone
godot --headless -- --server --port=9181 &
godot --headless -- --join=127.0.0.1:9181 --name=Ana --autopilot --autostart=2 --team-size=2 --score=2 \
    --voice-tone --voice-channel=team --quit-after-match --duration=60 &
godot --headless -- --join=127.0.0.1:9181 --name=Ben --autopilot --voice-tone --voice-channel=all \
    --quit-after-match --duration=60
```

Each client prints a `SUMMARY` line with the score, prediction correction stats, and the voice
frames it sent and received from each peer. All flags are listed at the top of `scripts/main.gd`.

## Layout

```
scripts/main.gd   App: screen router, command-line and test modes
scripts/core/     Settings, input bindings, PlayerInput, MatchConfig
scripts/game/     LevelData, LevelGenerator, LevelStore, LevelView, Player, Flag, MatchWorld, GameScreen
scripts/ai/       NavGraph (platformer pathfinding), BotBrain
scripts/net/      Net (lobby, snapshots, voice routing), Voice (mic, playback), Mulaw codec
scripts/ui/       Menus, lobby, settings, level editor, HUD, touch controls, theme
tools/            selftest scene, ASCII level dump
```

See [docs/ROADMAP.md](docs/ROADMAP.md) for architecture decisions and what's next.

## Game modes

- **Story**: pick a character and a difficulty (Beginner, Easy, Medium, Hard), then clear
  20 stages against 1-3 NPC characters, sometimes with NPC allies, sometimes outnumbered.
  Opponents get stronger stage by stage; your ability starts at level 1 and gains a level
  every 4 stages. Clearing a stage unlocks the next; progress saves per character and
  difficulty. Stages are defined in `scripts/game/story.gd`.

- **Classic**: no classes or abilities. Pure movement.
- **Ultra**: everyone picks a character in a 15-second pick phase (bots pick at random).
  Classes: Blink (teleport), Warden (team shield bubble), Smoke (smokescreen only your team
  sees through), Phantom (hologram that copies your moves), Climber (passive wall climb),
  Grappler (grappling hook, 2 charges, 3 at level 5), Leaper (passive higher jump + double jump).
- **Ability levels (Ultra):** each class levels up 1 to 5 during a match as you use it
  (XP = the ability's cooldown per use; Climber earns by climbing, Leaper by double jumps,
  plus bonus XP when a shield blocks a tag or a hologram gets popped). Each level adds a little
  range/duration and cuts the cooldown 6%. Every class keeps its own level, so you can switch
  away and come back.
- **Changing class (Ultra):** press C (d-pad down, or "Change class" in the pause menu).
  It takes effect when you next respawn. The "Testing: class changes apply instantly"
  match option makes it immediate.
- **Bot level:** 1 (Beginner) to 9 (Brutal) in match setup, like CPU levels. It scales reaction
  time, guard zone, speed, mistakes, jump precision, and how often bots dash and use abilities.

  Tuning numbers live in `scripts/game/loadouts.gd` and `scripts/ai/bot_brain.gd`.

Touch aiming: drag from the ability button to aim like a stick, or drag well past its ring to
aim straight at the spot under your finger. Tap to quick-fire (at your lock-on target if any).
The grapple preview shows exactly where the hook will catch, or a red X if it would miss.

Quick start: `./run.sh --play --mode=ultra` jumps straight into an Ultra match vs bots.
Add `--map=warden` (a preset map), `--no-minimap`, `--bot-level=1..9`, `--free-swap` (instant class changes) or `--touch` (touch controls on desktop).
