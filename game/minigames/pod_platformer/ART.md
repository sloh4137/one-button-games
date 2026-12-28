# Pod Platformer & Arena Art Checklist (Stages 6–9)

Replace any `placeholder` PNG below with your Affinity by Canva export under the **exact same filename** (or swap to the matching `.svg` path) — Godot re-imports automatically with no scene changes.

## Shared Character & Hats

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Character (`idle`, `run`, `jump`, `fall`, `flail`, `dance`) | `game/art/characters/blob/` | 512×512 | sketch / in use | Uses `blob_body.tres` + `blob_face.tres`; 4 characters ride visibly inside each pod's translucent lion costume |
| Pod Hats (10 hats) | `game/art/hats/hat_*.svg` | 256×256 | sketch / in use | Untinted; shared by all 4 pod-mates and shown on HUD badges |

## Shared 4-Player Pod Rig & Arena Stage 6 (G11 — Target Arena)

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Arena courtyard background | `game/art/background/pod_arena_bg.png` | 1920×1080 *(3840×2160 final)* | placeholder | Fixed full-screen wuxia training courtyard backdrop |
| Chinese lion dance vehicle overlay | `game/art/objects/pod_lion_vehicle.png` | 512×288 | placeholder | Slightly transparent (~56–66% alpha) overlay facing right so all 4 characters remain clearly visible inside |
| Chinese lion dance overlay (stunned) | `game/art/objects/pod_lion_stunned.png` | 512×288 | placeholder | Slightly transparent slumped/dizzy lion costume shown during the 2-second stun |
| Elevated arena platform | `game/art/objects/pod_platform.png` | 512×96 | placeholder | One-way jump-through wuxia wooden/stone platform |
| Courtyard ground floor | `game/art/objects/pod_ground.png` | 1920×96 | placeholder | Bottom floor strip spanning the fixed arena |
| Floating sword (idle / aiming) | `game/art/objects/pod_sword_idle.png` | 256×96 | placeholder | Horizontal sword pointing right; orbits around the lion's head and tilts to match the aiming ray |
| Sword shooting forward (frame 1) | `game/art/objects/pod_sword_shoot_01.png` | 256×96 | placeholder | Launch burst frame when the shooter releases the button |
| Sword shooting forward (frame 2) | `game/art/objects/pod_sword_shoot_02.png` | 256×96 | placeholder | Mid-flight blazing sword streak frame |
| Sword Qi forming (frame 1) | `game/art/objects/pod_sword_qi_01.png` | 192×192 | placeholder | 5-second recharge animation (0–33%): swirling Qi wisps where the sword circles |
| Sword Qi forming (frame 2) | `game/art/objects/pod_sword_qi_02.png` | 192×192 | placeholder | 5-second recharge animation (33–66%): condensing glowing Qi core |
| Sword Qi forming (frame 3) | `game/art/objects/pod_sword_qi_03.png` | 192×192 | placeholder | 5-second recharge animation (66–100%): sword silhouette taking shape before snapping ready |
| Target forming (frame 1) | `game/art/objects/pod_target_form_01.png` | 256×256 | placeholder | New target materializing frame 1 |
| Target forming (frame 2) | `game/art/objects/pod_target_form_02.png` | 256×256 | placeholder | New target materializing frame 2 |
| Target forming (frame 3) | `game/art/objects/pod_target_form_03.png` | 256×256 | placeholder | New target materializing frame 3 |
| Target idle | `game/art/objects/pod_target_idle.png` | 256×256 | placeholder | Active breakable wuxia bullseye target |
| Target break (frame 1) | `game/art/objects/pod_target_break_01.png` | 256×256 | placeholder | Impact crack & flash when hit by a sword |
| Target break (frame 2) | `game/art/objects/pod_target_break_02.png` | 256×256 | placeholder | Shattering target pieces flying outward |
| Target break (frame 3) | `game/art/objects/pod_target_break_03.png` | 256×256 | placeholder | Dispersing splinters & dust just before replacement target forms |
| Stun stars halo | `game/art/objects/pod_stun_stars.png` | 256×128 | placeholder | Spinning stars shown above a pod while stunned for 2 seconds |
| Stage 6 Title Card | `game/art/ui/pod_target_arena_title_card.png` | 800×600 | placeholder | Shown on the mini-game intro screen |
| Stage 6 Menu Icon | `game/art/ui/pod_target_arena_icon.png` | 400×300 | placeholder | Shown on the Free Play menu card |
