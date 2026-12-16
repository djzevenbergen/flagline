# Flagline roadmap

## Architecture decisions

- **GDScript, not C#.** Godot 4 C# projects haven't been able to export to the web (check before
  revisiting), and GDScript exports everywhere.
- **Compatibility renderer** (OpenGL ES 3 / WebGL 2). It runs in browsers, on older phones and on
  every desktop.
- **Input is actions, not keys.** Keyboard, gamepad and touch buttons fire the same actions
  (`scripts/core/input_setup.gd`).
- **Server-authoritative netcode over WebSockets.** `MatchWorld` in AUTHORITY mode runs the match
  (offline, on a hosting player, or on a headless dedicated server). Clients send a 2-byte
  `PlayerInput` every tick and get snapshots at 30 Hz.
  - The client predicts the local player, then corrects by rewinding to the server state and
    replaying unacknowledged inputs. Remote players are interpolated 6 ticks (100 ms) in the past.
  - WebSockets work on every export including browsers. They run over TCP, so a lost packet stalls
    the stream briefly.
- **Voice is relayed by the server**, which applies the channel (team / all) and proximity rules,
  so clients can't hear what they shouldn't. The codec is mu-law at 16 kHz: pure GDScript, works
  everywhere, 16 KB/s per speaker.
- **One level format** (`LevelData.to_dict()`) for generated maps, saved maps and sending maps to
  clients. `LevelStore.validate()` uses the bot nav graph to check every spawn can reach the
  enemy flag and get back.

## Done (prototype)

- Momentum platforming, CTF rules, lock-on, dash
- Mirrored level generator with reachability check
- Bots with platformer pathfinding (and they take over for players who leave)
- Main menu, offline setup, settings, pause menu
- Online lobby (teams, leader settings, start), host or dedicated server, join mid-match as spectator
- Client prediction + reconciliation, remote interpolation
- Voice chat: push to talk / open mic, team / all channel, proximity match setting, talking indicators
- Level editor: paint, mirror, flags, spawns, check, save/load, playtest, use in matches
- Touch controls (shown on touchscreens), gamepad bindings

## Next

1. **Playtest and tune feel** (`scripts/game/player.gd` constants, bot difficulty).
2. **Store/platform builds.**
   - Install export templates (Editor > Manage Export Templates).
   - Add export presets.
   - Microphone permissions: `RECORD_AUDIO` on Android, `NSMicrophoneUsageDescription` on iOS
     and macOS, and the microphone entitlement for signed macOS builds.
   - Web: serve over HTTPS and put TLS in front of the game server for `wss://`.
3. **Better transport.** Add `WebRTCMultiplayerPeer` (UDP-like) for native clients, plus a
   signaling endpoint. Keep WebSockets as the browser fallback.
4. **Better voice codec.** Opus via a GDExtension would cut voice bandwidth about 8x. Or move voice
   to an SFU if player counts grow. The routing rules in `Net.can_hear()` stay the same.
5. **Hosting and matchmaking.** Containerize the dedicated server and run it on a host with public
   ports. Add a small server browser / matchmaking service.
6. **Polish.** Sound effects, particles, character customization, rebindable controls, a mobile
   UI pass (bigger touch targets in menus), and an editor touch mode.

## Known prototype limits

- Prediction corrections occasionally reach about 30 px (around tags and dashes). They're smoothed
  visually, but tune with real latency.
- Mid-match joiners spectate until the next round.
- Level size is fixed at 120x36 tiles in the editor.
- Mic capture hasn't been tried by hand yet. Routing, codec and playback are tested with the
  `--voice-tone` test mode.
