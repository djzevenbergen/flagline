# Flagline online server: the room service plus headless game servers.
# Build and run with: docker compose up -d --build   (see server/README.md)

FROM golang:1.23-alpine AS lobby
WORKDIR /src
COPY server/lobby/ .
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /lobby .

FROM debian:bookworm-slim
ARG GODOT_VERSION=4.7.2
ARG TARGETARCH
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1 \
 && rm -rf /var/lib/apt/lists/*
RUN set -e; \
    case "$TARGETARCH" in arm64) A=arm64 ;; *) A=x86_64 ;; esac; \
    F="Godot_v${GODOT_VERSION}-stable_linux.$A"; \
    curl -fsSL -o /tmp/godot.zip "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/$F.zip"; \
    unzip -q /tmp/godot.zip -d /tmp; mv "/tmp/$F" /usr/local/bin/godot; chmod +x /usr/local/bin/godot; rm /tmp/godot.zip

RUN useradd --create-home --uid 10001 game
COPY --chown=game:game . /game
USER game
# Import once at build time so each room starts fast.
RUN godot --headless --path /game --import >/dev/null 2>&1 || true
COPY --from=lobby /lobby /usr/local/bin/lobby

ENV PORT=8080 GODOT=godot GAME_PATH=/game
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s CMD curl -fs http://127.0.0.1:8080/healthz || exit 1
CMD ["lobby"]
