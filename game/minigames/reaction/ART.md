# Reaction Game Art Checklist

Replace any `placeholder` PNG below with your Affinity by Canva export under the **exact same filename** (or swap to the matching `.svg` path) — Godot re-imports automatically with no scene changes.

## Shared Character & Hats

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Character (`idle`, `run`, `jump`, `flail`, `dance`) | `game/art/characters/blob/` | 512×512 | sketch / in use | Uses `blob_body.tres` + `blob_face.tres` |
| Pod Hats (10 hats) | `game/art/hats/hat_*.svg` | 256×256 | sketch / in use | Untinted |

## Blocking Arrows (Story #3 — G9)

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Archery lane background | `game/art/background/blocking_arrows_bg.png` | 1280×720 | placeholder | Drawn inside each player's `SplitScreen` `ROWS` lane |
| Target wall behind player | `game/art/objects/blocking_arrows_wall.png` | 256×384 | placeholder | Sits behind the player on the left; missed arrows stay embedded here across all 5 cycles |
| Instructor (idle) | `game/art/objects/blocking_arrows_instructor_idle.png` | 256×384 | placeholder | Archery instructor standing idle on the right side of the lane |
| Instructor (draw bow) | `game/art/objects/blocking_arrows_instructor_draw.png` | 256×384 | placeholder | Drawing bow back during the 1–5s wait before `"GO!"` |
| Instructor (fire) | `game/art/objects/blocking_arrows_instructor_fire.png` | 256×384 | placeholder | Follow-through pose when `"GO!"` fires the arrow |
| Intact arrow (embedded) | `game/art/objects/blocking_arrows_arrow.png` | 256×96 | placeholder | Pointing left; embedded in the wall behind the player on any miss or early false start |
| Cut arrow half (front / head) | `game/art/objects/blocking_arrows_arrow_half_front.png` | 160×96 | placeholder | Front half tumbling away when the player cuts the arrow on time |
| Cut arrow half (back / fletching) | `game/art/objects/blocking_arrows_arrow_half_back.png` | 160×96 | placeholder | Back half tumbling away when the player cuts the arrow on time |
| Sword slash arc | `game/art/objects/blocking_arrows_slash.png` | 256×256 | placeholder | Bright slash flash across the cut point in front of the player |
| Title card | `game/art/ui/blocking_arrows_title_card.png` | 800×600 | placeholder | Shown on the mini-game intro screen |
| Menu icon | `game/art/ui/blocking_arrows_icon.png` | 400×300 | placeholder | Shown on the Free Play menu card |
