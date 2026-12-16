# Flagline

2D side-scrolling capture the flag with momentum platforming. Teams of up to 3, generated or
player-built levels, online play with voice chat, and bots that fill empty slots. Built with Godot
4.7 (GDScript, Compatibility renderer), so one project exports to Windows, macOS, Linux, iOS,
Android and the browser.

## Play

```sh
godot --path .     # main menu: Play vs bots, Host, Join, Level editor, Settings
```

| Action | Keyboard | Gamepad | Touch |
|---|---|---|---|
| Move | A/D or arrows | left stick / d-pad | < > |
| Jump (hold for height, against a wall to wall-jump) | Space / W / Up | A | JUMP |
| Dash (homes toward your lock target) | K / Shift | X | DASH |
| Lock-on (hold) | L | RB / RT | LOCK |
| Push to talk | V | LB | |
| Voice channel Team / All | B | d-pad up | |
| Menu | Esc | Start | |
| New map (offline) | R | Back | |

## Rules

- Grab the enemy flag and carry it across the center line onto your half to score.
- Touch an enemy while they're on **your** half to tag them. They respawn at their base after 2s,
  and a flag they were carrying goes home.
- Holding L locks onto the nearest enemy on your screen. The camera frames you both and your dash
  homes in on them.

## Online

- **Host:** Main menu, then Host online game. The lobby lists the LAN addresses to share. Port
  9080 (TCP) must be reachable for players outside your network.
- **Join:** type the host's address (`192.168.1.20`, `host:9080` or a `ws://` / `wss://` URL).
- **Dedicated server:** `godot --headless --path . -- --server --port=9080`. The first player to
  join becomes the lobby leader.
- The lobby leader picks team size (1v1 to 3v3), score to win, map (random, seed, or one of their
  saved custom levels) and proximity voice. Bots fill empty slots. If someone leaves mid-match, a
  bot takes over their player.
- Voice: push to talk (V) or open mic, set in Settings. B switches between talking to your team
  and the whole server. With proximity voice on, you only hear players who are on your screen.
  The server decides who hears what.
- Browser builds can join but not host. They need HTTPS for the microphone, and then the server
  needs `wss://` (TLS in front of it).

## Level editor

Paint with the left mouse button, erase with the right, pan with the middle button or WASD, zoom
with the wheel. Mirror (on by default) keeps both halves identical. The Flag and Spawn tools place
team markers. Check reports whether every spawn can reach the enemy flag and get back. Levels are
saved to `user://levels/*.json` and appear in the Map list for offline and online matches.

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
