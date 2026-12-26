# Rhythm Games Art Checklist

Replace any `placeholder` PNG below with your Affinity by Canva export under the **exact same filename** (or swap to the matching `.svg` path) — Godot re-imports automatically with no scene changes.

## Shared Character & Hats

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Character (`idle`, `run`, `jump`, `flail`, `dance`) | `game/art/characters/blob/` | 512×512 | sketch / in use | Uses `blob_body.tres` + `blob_face.tres` |
| Pod Hats (10 hats) | `game/art/hats/hat_*.svg` | 256×256 | sketch / in use | Untinted |

## Cutting Logs (Story #2 — G8)

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Pod dojo background | `game/art/background/cutting_logs_bg.png` | 1280×720 | placeholder | Drawn inside each pod sub-window |
| Horizontal player lane strip | `game/art/objects/cutting_logs_lane.png` | 1024×160 | placeholder | Light neutral fill — softly tinted per player color |
| Chopping block | `game/art/objects/cutting_logs_block.png` | 256×256 | placeholder | Sits in front of each player on the left |
| Beat hit-zone indicator | `game/art/objects/cutting_logs_hit_zone.png` | 256×256 | placeholder | White-fill target frame — tinted to player color & pulses on the beat |
| Intact wood log | `game/art/objects/cutting_logs_log.png` | 256×160 | placeholder | White/light-gray fill + dark ink outline — tinted with the target player's color! |
| Sliced log half | `game/art/objects/cutting_logs_log_half.png` | 160×160 | placeholder | White/light-gray fill + dark outline — spawns as 2 tumbling halves in player's color |
| Bomb | `game/art/objects/cutting_logs_bomb.png` | 256×256 | placeholder | Untinted dark bomb + red danger warning — hitting deducts 1 point |
| Bomb explosion flash | `game/art/objects/cutting_logs_explosion.png` | 320×320 | placeholder | Shown when a player accidentally slices a bomb |
| Sword slash arc | `game/art/objects/cutting_logs_slash.png` | 256×256 | placeholder | Flashes across the chopping zone on every swing |
| NPC thrower (idle) | `game/art/objects/cutting_logs_npc_idle.png` | 256×384 | placeholder | Instructor standing on the right side of each pod rectangle |
| NPC thrower (throw) | `game/art/objects/cutting_logs_npc_throw.png` | 256×384 | placeholder | Active tossing pose when launching logs/bombs |
| Title card | `game/art/ui/cutting_logs_title_card.png` | 800×600 | placeholder | Shown on the mini-game intro screen |
| Menu icon | `game/art/ui/cutting_logs_icon.png` | 400×300 | placeholder | Shown on the Free Play menu card |
| Center grid art | `game/art/ui/cutting_logs_center_art.png` | 1280×720 | placeholder | Fills the centered empty cell in the pod split-screen grid (e.g. middle of 3×3 for 8 pods) |

## Cultivating Qi (Story #4 — G8)

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Sitting character + Dantian guide template | `game/art/templates/template_character_sit_512.svg` | 512×512 | template | Import as locked `_Guides` layer in Affinity; align dantian to `(256, 352)` |
| Dojo courtyard background | `game/art/background/cultivating_qi_bg.png` | 1920×1080 *(3840×2160 final)* | placeholder | Full shared screen overlooking central stage |
| Central pavilion stage | `game/art/objects/cultivating_qi_stage.png` | 1024×320 | placeholder | Elevated stage at top-center of courtyard |
| Meditating Qi master | `game/art/objects/cultivating_qi_master.png` | 256×256 | placeholder | Instructor seated on the central stage pulsing on the beat |
| Individual meditation mat | `game/art/objects/cultivating_qi_mat.png` | 256×160 | placeholder | Drawn beneath each sitting player |
| Converging / center target ring | `game/art/objects/cultivating_qi_ring.png` | 256×256 | placeholder | White ring with dark outline — tinted per player & shrinks inward to center |
| Qi swirl effect | `game/art/objects/cultivating_qi_swirl.png` | 160×160 | placeholder | Orbits around player on `GOOD` / `PERFECT` hits |
| Grimace overlay | `game/art/objects/cultivating_qi_grimace.png` | 160×160 | placeholder | Shown briefly over player on `BAD` / `MISS` |
| Title card | `game/art/ui/cultivating_qi_title_card.png` | 800×600 | placeholder | Shown on the mini-game intro screen |
| Menu icon | `game/art/ui/cultivating_qi_icon.png` | 400×300 | placeholder | Shown on the Free Play menu card |
