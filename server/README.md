# Flagline online server

A small room service plus headless Flagline game servers, in one Docker container.

- A player clicks **Create online room** and gets a 5-letter code (e.g. `KX7PQ`) and an invite link.
- Friends type the code, or paste the link, into **Join**.
- Each room is its own headless game server. It shuts down after 5 minutes with nobody in it.
- Everything goes through one port (8080), which only listens on this computer. Tailscale Funnel
  or a reverse proxy makes it public over HTTPS.

## Run it

```sh
docker compose up -d --build    # from the project folder; rebuild after game changes
docker compose logs -f          # watch rooms open and close
docker compose down             # stop it
```

Check it's up: `curl localhost:8080/healthz` prints `ok`.

## Make it public with Tailscale Funnel (no router changes)

```sh
tailscale funnel --bg 8080      # publish https://<this-machine>.<tailnet>.ts.net
tailscale funnel status         # shows the public address
tailscale funnel --https=443 off   # stop publishing
```

The first time, Tailscale prints a link to approve Funnel for your tailnet.

Then, in Flagline: **Settings > Game server**, paste the `https://...ts.net` address, click
**Done**, and use **Create online room**. Friends don't need Tailscale or the server setting.
They paste the invite link (`https://.../r/CODE`) into Join.

While Funnel is on, anyone with the address can reach the room service, so turn it off when
you're not playing. The service limits rooms (`MAX_ROOMS`) and how many rooms one address can
create (`ROOMS_PER_IP`). Change them in `docker-compose.yml`.

## Run it in the cloud later

The same container runs on any Linux VM with Docker (AWS, Google Cloud, a VPS):

1. Copy the project to the VM and run `docker compose up -d --build`.
2. Put HTTPS in front of port 8080. Caddy does it in one line once a domain points at the VM:
   `caddy reverse-proxy --from games.example.com --to localhost:8080`.
3. Set `DEFAULT_SERVER` in `scripts/core/settings.gd` to `https://games.example.com` before
   exporting, so players never have to type it.

## API

| Request | Result |
|---|---|
| `POST /api/rooms` | `{"code": "KX7PQ"}` |
| `GET /api/rooms/<code>` | 200 if the room exists, 404 if not |
| `GET /r/<code>` | a page explaining how to join (what invite links open in a browser) |
| `GET /play/<code>` | WebSocket, forwarded to that room's game server |
| `GET /healthz` | `ok` |
