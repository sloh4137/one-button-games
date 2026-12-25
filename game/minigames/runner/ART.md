# Mass Runner Art Checklist

Replace any `placeholder` PNG below with your Procreate export under the **exact same filename** — Godot re-imports it automatically with no code or scene changes.

## Shared Character & Hats

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Character (`idle`, `run`, `jump`, `peak`, `fall`, `land`, `flail`, `dance`) | `game/art/characters/blob/` | 512×512 | sketch / in use | Uses `blob_body.tres` + `blob_face.tres` |
| Pod Hats (10 hats) | `game/art/hats/hat_*.svg` | 256×256 | sketch / in use | Untinted |

## Runner Rows (G7)

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Low jump obstacle (tap) | `game/art/objects/runner_obstacle_low.png` | 256×224 | placeholder | Short obstacle cleared by a quick tap (low jump) |
| High jump obstacle (hold) | `game/art/objects/runner_obstacle_high.png` | 256×432 | placeholder | Tall obstacle requiring a held jump (high jump) |
| Row lane background | `game/art/background/runner_row_bg.png` | 1280×720 | placeholder | Scrolls horizontally with parallax inside each lane |
| Ground strip | `game/art/background/runner_ground.png` | 1280×180 | placeholder | Scrolls horizontally along the bottom of each lane |
| Title card | `game/art/ui/runner_rows_title_card.png` | 800×600 | placeholder | Shown on the mini-game intro screen |
| Menu icon | `game/art/ui/runner_rows_icon.png` | 400×300 | placeholder | Shown on the Free Play menu card |

## Hurdle Race (G8 — planned)

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Hurdle (standing) | `game/art/objects/hurdle_standing.png` | 256×256 | pending (G8) | Low + tall variants |
| Hurdle (knocked over) | `game/art/objects/hurdle_fallen.png` | 256×256 | pending (G8) | Shown after clipping |
| Track background & lanes | `game/art/background/hurdle_track_bg.png` | 3840×2160 | pending (G8) | 8 staggered lanes + finish line |
| Title card / menu icon | `game/art/ui/hurdle_race_*.png` | 800×600 / 400×300 | pending (G8) | Menu & title screen |
