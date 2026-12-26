# Flappy Sword Flying Art Checklist

Replace any `placeholder` PNG below with your Affinity by Canva export under the **exact same filename** (or swap to the matching `.svg` path) — Godot re-imports automatically with no scene changes.

## Shared Character & Hats

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Character (`idle`, `sword_flying`, `flail`, `dance`) | `game/art/characters/blob/` | 512×512 | sketch / in use | Uses `blob_body.tres` + `blob_face.tres`; plays `sword_flying` continuously during flight once added (falls back to `idle` until then) |
| Pod Hats (10 hats) | `game/art/hats/hat_*.svg` | 256×256 | sketch / in use | Untinted |

## Flappy Sword Flying (Story #5 — G10)

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Shared sky background | `game/art/background/flappy_sword_sky_bg.png` | 1920×1080 *(3840×2160 final)* | placeholder | Scrolls behind the bordered flight tier(s) |
| Top mountain/cloud scenery strip | `game/art/background/flappy_sword_top_scenery.png` | 1920×320 | placeholder | Dedicated top ~15% scenery strip where the giant monster peeks, roars, and looms |
| Flying sword | `game/art/objects/flappy_sword_sword.png` | 256×96 | placeholder | Pointing right; drawn directly beneath each riding character's feet |
| Normal obstacle wall (Act 1) | `game/art/objects/flappy_sword_wall_normal.png` | 256×640 | placeholder | Top & bottom obstacle segments for Act 1 training flight (grass/wood/stone) |
| Corrupted purple-Qi wall (Act 2) | `game/art/objects/flappy_sword_wall_qi.png` | 256×640 | placeholder | Top & bottom corrupted walls formed by purple Qi flowing from the monster |
| Flowing purple Qi stream | `game/art/objects/flappy_sword_qi_stream.png` | 256×256 | placeholder | Swirling purple Qi orbs/streams pouring from the monster into incoming Act 2 walls |
| Giant monster (peeking) | `game/art/objects/flappy_sword_monster_peek.png` | 512×320 | placeholder | Peeks out from the top scenery strip near the end of Act 1 |
| Giant monster (chase / idle) | `game/art/objects/flappy_sword_monster_idle.png` | 512×320 | placeholder | Stays onscreen in the top scenery during the Act 2 chase |
| Giant monster (roaring) | `game/art/objects/flappy_sword_monster_roar.png` | 512×320 | placeholder | Full reveal roar pose triggering the Act 1 → Act 2 shift |
| Chinese lion dance vehicle cache | `game/art/objects/flappy_sword_lion_cache.png` | 512×320 | placeholder | Slightly transparent Chinese lion dance vehicle waiting at the finish line (bridges into Stage 6!) |
| Title card | `game/art/ui/flappy_sword_title_card.png` | 800×600 | placeholder | Shown on the mini-game intro screen |
| Menu icon | `game/art/ui/flappy_sword_icon.png` | 400×300 | placeholder | Shown on the Free Play menu card |
