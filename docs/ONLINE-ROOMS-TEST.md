# Testing online rooms with a friend

Step-by-step for the first real test of online rooms over Tailscale Funnel. How the server works
is in [server/README.md](../server/README.md).

## 1. Start the room server (your Mac)

```sh
cd flagline
docker compose up -d --build     # rebuilds with the latest game code
curl localhost:8080/healthz      # should print: ok
```

## 2. Publish it with Tailscale Funnel

```sh
tailscale funnel --bg 8080
```

- The first time, Tailscale prints a link: open it and approve Funnel for your tailnet, then run
  the command again.
- `tailscale funnel status` shows your public address, `https://<machine>.<tailnet>.ts.net`.
- Check it from outside, e.g. on your phone with Wi-Fi off: open `https://<address>/healthz`.
  It should say `ok`.

## 3. Give your friend a build that has rooms

Release v0.1.0 doesn't have the room buttons, so publish a new release first:

1. Bump `application/version` and `application/short_version` in `export_presets.cfg` (e.g. 0.1.1).
2. Build and publish:
   ```sh
   tools/release.sh
   gh release create v0.1.1 export/Flagline-windows.zip export/Flagline-mac.zip --title "Flagline 0.1.1"
   ```

(v0.1.0 can still join a room by pasting `wss://<address>/play/<CODE>` into Join, if you're in a hurry.)

## 4. Play

1. In Flagline: **Settings > Game server**, paste `https://<address>`, click **Done**.
2. Main menu: **Create online room**. The lobby shows the code and **Copy invite link**.
3. Send your friend the invite link. They paste it into **Join** on the main menu.
4. You're the lobby leader: pick the settings and **Start match**.

## 5. Afterwards

```sh
tailscale funnel --https=443 off   # stop publishing (do this every time)
docker compose down                # stop the room server
```

## Things to check during the test

- [ ] Room creation works through the public address (not just localhost)
- [ ] Friend joins from the invite link; also try typing just the code (needs their Game server set)
- [ ] Movement feels smooth for both of you (Funnel relays traffic, so watch for lag)
- [ ] Voice chat: team channel, All channel, proximity voice
- [ ] Leaving and rejoining the same room; the room closes 5 minutes after everyone leaves
      (`docker compose logs -f` shows rooms opening and closing)
- [ ] Windows: the build starts, the controller works, and Windows Firewall doesn't block it

## Known issues

- **Mac voice chat:** the Mac build may not get microphone access yet. macOS needs the game to
  request it, and Godot needs the microphone permission turned on in the Mac export settings
  (`privacy/microphone_usage_description` is set; check that the app appears in System Settings >
  Privacy & Security > Microphone). Windows isn't affected.
- **Lag over Funnel:** Funnel routes traffic through Tailscale's relays. If it feels laggy, the
  next step is a cloud VM (see server/README.md).
- The server logs a harmless `ready_state != STATE_OPEN` error when two players disconnect at
  the same moment.
