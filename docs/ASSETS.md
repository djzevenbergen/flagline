# Flagline asset list

Sizes come from the game: tiles are **24×24 px**, the player hitbox is **16×28 px**, the camera
shows **1280×720** world pixels, and a level is **2880×864 px** (120×36 tiles). The project already
uses nearest-neighbour filtering, so **pixel art at 1:1 scale** fits with no code changes. That's
the recommended direction.

## Ground rules

- **Images:** PNG, 32-bit RGBA, sRGB. Draw at 1:1 game scale; Godot scales the whole screen.
- **One art set for both teams.** Draw anything team-coloured (character body, flag cloth, base
  markers) with the **four reserved greys**: `#5a5a5a` shadow, `#8a8a8a` mid, `#b4b4b4` light,
  `#dcdcdc` highlight. `shaders/team_recolor.gdshader` swaps exactly those four for shades of
  blue or orange; every other colour stays as drawn. Don't use those exact greys for anything
  that shouldn't change colour.
- **Palette:** `assets_src/palettes/flagline.gpl` (32 colours: the 4 team greys + neutrals and
  accents that match the current look). Team blue and orange are left out on purpose.
- **Animations:** one horizontal strip PNG per animation, frames left to right. The game counts
  frames from the width and sets the frame rates itself.
- **SFX:** WAV, 16-bit, 44.1 kHz, **mono**. Trim silence; peak around -3 dBFS.
- **Music:** OGG Vorbis, 44.1 kHz stereo, ~160 kbps, made to loop seamlessly (note the loop
  point). Master around **-14 LUFS**.
- Put files in `assets/` using the folders below, with names in `snake_case`.

---

## 1. Characters (`assets/sprites/characters/<name>/`, default `assets/sprites/player/`)

Each character has its own folder: `characters/blink/`, `warden/`, `smoke/`, `phantom/`,
`climber/`, `grappler/`, `leaper/`. They start out filled with **generated placeholders**
(`tools/make_character_art.gd`) that you open in Pixelorama and redraw. Same file names and
format in every folder. Missing animations fall back to a similar one; a character with no
`player_idle.png` uses `assets/sprites/player/` (also used in Classic mode), and with no art
there either the game draws its built-in shapes. Re-running the generator never overwrites a
folder that already has art unless you pass `-- --force`.

Keep each character's body in the four team greys so it recolours per team, and give the
character its own accent colours (visor, gear) from the palette; those stay as drawn.

Canvas **32×32** per frame. The body stands ~16 wide × 28 tall, feet on the bottom pixel row,
centered. Faces **right**; the game flips it.

| Animation | Frames | Notes |
|---|---|---|
| `idle` | 4 | slight breathing loop |
| `run` | 8 | loop; strong lean, it's a momentum game |
| `jump_rise` | 2 | |
| `jump_peak` | 1 | |
| `fall` | 2 | loop |
| `land` | 3 | squash, plays once |
| `wall_slide` | 2 | loop, pressed against a wall on the right |
| `wall_jump` | 3 | push-off |
| `dash` | 3 | stretched pose |
| `tagged` | 6 | gets tagged and vanishes |
| `respawn` | 6 | materializes |
| `climb` | 4 | climbing a wall on the right (Climber; falls back to `wall_slide`) |
| `grapple` | 2 | pulled along the rope, arm up-forward (falls back to `jump_rise`) |

Total: about 45 frames per character, recoloured per team. The carried flag is a separate overlay (section 2).

*Later, for customization:* swappable hats or visors at 32×32, same frame layout as the body.

## 2. Flag (`assets/sprites/flag/`)

| File | Size | Frames | Notes |
|---|---|---|---|
| `flag_wave` | 24×40 per frame | 6 | pole + cloth, greyscale cloth for recolour, pole base on bottom row |
| `flag_carried` | 16×24 per frame | 4 | smaller version shown on the carrier's back |
| `flag_base` | 48×16 | 1 | pedestal/plate under the home flag |
| `flag_base_glow` | 64×32 | 4 | pulsing glow, additive |

## 3. Tiles and map looks (`assets/tiles/<theme>/`)

**Live now:** every map has a look (theme): `default` plus one per character (`blink`,
`warden`, `smoke`, `phantom`, `climber`, `grappler`, `leaper`). Each theme folder holds
placeholder textures from `tools/make_map_art.gd`; redraw them in Pixelorama, keeping the sizes:

| File | Size | Notes |
|---|---|---|
| `tile.png` | 24×24 | inside of solid tiles, tiled. Must wrap seamlessly. Tinted slightly toward each team's colour |
| `top.png` | 24×6 (transparent below the edge) | drawn on the top of every exposed tile: grass, trim, studs |
| `water.png` | 24×24 | water pattern, drawn semi-transparent over players (they look submerged) |
| `background.png` | any, e.g. 128×128 | tiled behind the whole map. Keep it low-contrast |

Delete a file to fall back to the theme's flat colours (set in `scripts/game/map_themes.gd`,
along with each theme's name). Rerunning the tool skips folders that already have a `tile.png`;
`-- --force` overwrites them.

**Later:** the full autotile set below, for a TileMapLayer with **terrain autotiling**.

| File | Size | Notes |
|---|---|---|
| `terrain_solid.png` | 24×24 tiles, **47-tile blob set** (or a 16-tile "sides only" set to start) | the only collision terrain. Draw one neutral set; the game tints each half. Godot's "Match Corners and Sides" template; it builds edges and inner corners automatically |
| `center_line.png` | 8×48 | vertically tileable dashed strip for the center line |
| `base_zone.png` | 24×24 | tileable floor/back marking for each team's base area (greyscale, recoloured) |
| `props.png` | 24×24 or 48×48 each, 8–12 props | optional decoration: vents, pipes, lights, grass tufts. No collision |

## 4. Backgrounds (`assets/backgrounds/`)

Parallax layers, each **1280×720**, **seamless horizontally** (left edge meets right edge).

| File | Size | Notes |
|---|---|---|
| `bg_sky.png` | 1280×720 | farthest layer, barely moves (or a gradient; a shader can do this) |
| `bg_far.png` | 1280×720 | distant silhouettes, transparent top |
| `bg_mid.png` | 1280×720 | closer silhouettes, transparent top |
| `bg_fog.png` | 1280×360 | optional soft fog band near the floor, transparent |
| `menu_bg.png` | 1920×1080 | menu/lobby backdrop (can be a composite of the layers) |

For variety later, make 2–3 themes (e.g. `night_city`, `industrial`, `canyon`) with the same
four layers each.

## 5. Effects (`assets/sprites/fx/`)

| File | Frame size | Frames | Used for |
|---|---|---|---|
| `dust_jump` | 16×16 | 5 | puff on jump |
| `dust_land` | 24×12 | 5 | puff on landing |
| `wall_slide_spark` | 8×8 | 4 | particles while sliding |
| `dash_streak` | 32×16 | 4 | dash trail (replaces the drawn circles) |
| `tag_burst` | 48×48 | 8 | someone gets tagged |
| `capture_burst` | 96×96 | 10 | flag captured |
| `pickup_flash` | 32×32 | 5 | flag picked up |
| `lock_reticle` | 48×48 | 2 | lock-on brackets (white; tinted in code) |
| `voice_waves` | 12×12 | 3 | "talking" indicator over heads |

## 6. UI (`assets/ui/`)

| File | Size | Notes |
|---|---|---|
| `logo.png` | 1024×256 | game title wordmark, transparent |
| `button_*.png` | 48×48 | **9-slice** (corners 12 px): `normal`, `hover`, `pressed`, `disabled` |
| `panel.png` | 64×64 | 9-slice menu panel (corners 16 px) |
| `field.png` | 48×48 | 9-slice text field background |
| `checkbox_on/off.png` | 24×24 | |
| `slider_grabber.png` | 24×24 | |
| `dropdown_arrow.png` | 16×16 | |
| `touch_left/right/jump/dash/lock.png` | 192×192 | phone controls; drawn at 2× for sharp high-DPI screens. Semi-transparent |
| `minimap_player.png` | 8×8 | white, tinted per team |
| `minimap_flag.png` | 8×8 | |
| `hud_score_panel.png` | 320×64 | backing for the score at top center |
| `editor_tools.png` | 24×24 × 6 | paint, erase, flag, spawn, mirror, check |
| `cursor.png` | 32×32 | optional editor cursor, hotspot top-left |

**Fonts** (`assets/fonts/`): one display font for titles and score, one readable UI font. TTF/OTF
with the OFL license (free to ship), e.g. from Google Fonts. Pick a pixel font if you go pixel art.

## 7. App icons and splash (`assets/icons/`)

| File | Size | For |
|---|---|---|
| `icon_1024.png` | 1024×1024 | master. Godot builds Windows `.ico`, macOS and iOS icons from this |
| `icon_android_fg.png` | 432×432 | Android adaptive icon foreground (keep art inside the center 288×288) |
| `icon_android_bg.png` | 432×432 | Android adaptive background (solid or simple) |
| `icon_monochrome.png` | 432×432 | Android 13+ themed icon (white on transparent) |
| `favicon.png` | 256×256 | web build |
| `splash.png` | 1920×1080 | boot splash |

Store art (Steam capsules, App Store screenshots) comes later; sizes are set by each store.

## 8. Sound effects (`assets/sfx/`, WAV mono)

**Player**

| File | Length | Notes |
|---|---|---|
| `jump` | 0.15 s | 2–3 variations (`jump_1..3`) so it doesn't get repetitive |
| `wall_jump` | 0.2 s | snappier than jump |
| `land_soft`, `land_hard` | 0.15 s | hard = big fall |
| `footstep_1..4` | 0.08 s | quiet |
| `wall_slide_loop` | 1 s loop | |
| `dash` | 0.25 s | whoosh |
| `dash_ready` | 0.1 s | soft blip when the cooldown ends |
| `lock_on`, `lock_off` | 0.15 s | UI-like targeting beeps |
| `tag_hit` | 0.3 s | you tagged someone |
| `tagged` | 0.5 s | you got tagged |
| `respawn` | 0.5 s | |

**Flag and match**

| File | Length | Notes |
|---|---|---|
| `flag_taken_by_us` | 0.6 s | positive sting |
| `flag_taken_by_them` | 0.8 s | alarm |
| `flag_returned` | 0.5 s | |
| `capture_us` | 1.5 s | fanfare sting |
| `capture_them` | 1.5 s | negative sting |
| `cross_center` | 0.3 s | subtle whoosh crossing the line with a flag |
| `countdown_tick`, `countdown_go` | 0.2 s / 0.5 s | match start |
| `match_win`, `match_lose` | 3–5 s | can double as music stings |

**UI, voice and editor**

| File | Length |
|---|---|
| `ui_hover`, `ui_click`, `ui_back`, `ui_error` | 0.05–0.2 s |
| `lobby_join`, `lobby_leave` | 0.3 s |
| `ptt_on`, `ptt_off` | 0.05 s (push-to-talk clicks) |
| `voice_channel_switch` | 0.1 s |
| `editor_place`, `editor_erase`, `editor_save` | 0.05–0.3 s |

**Ambience (optional):** `ambience_<theme>_loop` 30–60 s stereo loop per background theme.

About 45 files total.

## 9. Music (`assets/music/`, OGG, loopable)

| File | Length | Notes |
|---|---|---|
| `menu_theme` | 1.5–2 min loop | also plays in settings |
| `lobby_theme` | 1.5–2 min loop | or reuse the menu theme |
| `match_1`, `match_2`, `match_3` | 2–3 min loops | upbeat, ~130–150 BPM |
| `match_*_intensity` | same length/BPM as its match track | **optional stem** that fades in while a flag is being carried. Export from the same project so they stay in sync |
| `editor_theme` | 2 min loop | calm |
| `victory_sting`, `defeat_sting` | 5–8 s | end of match |

---

## Software

| Job | Use | Cost | Why |
|---|---|---|---|
| Sprites, animation, tiles, FX, UI pieces | **Pixelorama** | free | built with Godot; layers, animation tags, onion skinning, tile mode, sprite-sheet export |
| Backgrounds | Pixelorama (pixel) or **Krita** (painted) | free | Pixelorama's tile mode and Krita's wrap-around mode help with seamless layers |
| Logo, icons, splash | **Figma** or Inkscape | free | vector, exports PNG at any size |
| Setting up tiles | Godot's own TileSet editor | free | paint terrain bits on the 47-tile set |
| Retro SFX | **jsfxr** / ChipTone (browser) | free | instant game-y sounds |
| Layered SFX and stings | **Ableton Live** (you have it) + recorded sounds | owned | Wavetable, Operator and Drift for whooshes, UI tones and stings; layer recordings on top |
| Music, loops and intensity stems | **Ableton Live** | owned | Session view suits loop-based game music; export stems for the intensity layer |
| Loudness check | Youlean Loudness Meter | free | hit -14 LUFS |
| Converting WAV to OGG | **ffmpeg** (`brew install ffmpeg`) | free | Ableton can't export OGG |

## Pixelorama workflow (sprites)

**One-time setup**
1. Palettes panel, then import `assets_src/palettes/flagline.gpl`.
2. Keep your `.pxo` project files in `assets_src/sprites/` (Godot ignores `assets_src/`, git keeps them).

**The character** (`assets_src/sprites/player.pxo`)
1. New project, **32×32**, transparent.
2. Import `assets_src/guides/player_frame_guide.png` as a new layer and lock it. The red box is
   the 16×28 hitbox, so the body should fill it and the feet sit on the bottom row. Draw facing **right**.
3. Animate on a layer above it. Turn on onion skinning. Give each animation its own frame range
   and an **animation tag** named exactly as in section 1 (`idle`, `run`, `jump_rise`, ...).
4. Set the frame durations however you like while drawing. The game uses its own frame rates
   (idle 8, run 14, dash 18 fps, and so on; see `scripts/game/player_art.gd`).
5. **Hide the guide layer**, then export each tag: File, Export, the **Spritesheet** tab, pick the
   tag under frames, a **single row**, and save as
   `assets/sprites/player/player_<tag>.png` (for example `player_run.png`).
6. Run `./run.sh` (it imports new art, then starts the game). What you exported shows up
   immediately. Animations you haven't drawn yet fall back to a similar one (run falls back to
   idle, wall slide to fall, and so on). With no `player_idle.png` at all, the old built-in shapes are used.

**Tips**
- Start with `idle` and `run`; those two make it feel real.
- Keep a 1 px dark outline (`ink #0b0e17`) so players read against any background.
- The visor/face side shows which way you're facing; the game flips the sprite for left.
- `tagged` plays once where the player was tagged; `respawn` plays once at spawn.
- If you lose the palette or guides, `godot --headless -s tools/make_art_guides.gd` writes them
  again.

## Ableton export settings

**Music loops**
- Make each loop exactly N bars at a fixed tempo.
- Export with **Render as Loop** turned on. Live wraps reverb and delay tails back into the start,
  so the loop has no click or gap.
- Use WAV, 44.1 kHz, 24-bit, normalize off. Keep a Youlean Loudness Meter (free plugin) on the
  master and aim for about -14 LUFS integrated.
- **Intensity stem:** put the extra layer (drums, lead) in its own group. Export the base mix and
  the stem separately (Rendered Track: individual tracks or groups) over the *same* time range,
  so they stay in sync in the game.
- Stings: export with tails (no Render as Loop), add a short fade-out.

**Sound effects**
- Keep one Live set, one locator per sound, and export each by selecting its time range.
- Use WAV, 44.1 kHz, 16-bit, dither on, **Convert to Mono** on, normalize off. Trim the start so
  the sound begins immediately; any delay at the start feels like input lag in a platformer.
- Make 2–3 variations of frequent sounds (jump, footsteps) by changing pitch or the layer a little.

**Converting music to OGG** (sound effects stay WAV):
```sh
ffmpeg -i menu_theme.wav -c:a libvorbis -q:a 6 menu_theme.ogg
```
Keep the Ableton projects and full-quality WAVs outside the game folder (or in `assets_src/` with an empty `.gdignore` file inside so Godot skips it)
so the game only ships the exports.

## Suggested order

1. Character (idle, run, jump, fall, wall slide), the 16-tile terrain set and one background:
   the game looks finished from just these.
2. Core SFX: jump, land, dash, tag, flag taken, capture, UI click.
3. One match track and a menu theme.
4. FX, remaining animations, UI skin, icons.
5. Extra themes, intensity stems, customization.

When a batch is ready, drop it into `assets/` and I'll wire it in: sprite animations, the
TileMapLayer with terrain, parallax, the team-recolour shader, the audio manager and music
crossfades.
