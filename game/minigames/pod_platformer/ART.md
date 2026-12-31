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

## Stage 7 — Pill-Refining Platform Waves (G12a)

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Pill-refining arena background | `game/art/background/waves_arena_bg.png` | 1920×1080 *(3840×2160 final)* | placeholder | Wuxia alchemy pavilion courtyard backdrop |
| Instructor refining pose | `game/art/objects/waves_instructor_refine.png` | 256×256 | placeholder | Instructor meditating/channeling Qi in the middle of the arena |
| Alchemy cauldron / pot | `game/art/objects/waves_cauldron.png` | 256×256 | placeholder | Pill-refining cauldron sitting in front of the instructor |
| Spirit herb 1 (jade leaf) | `game/art/objects/waves_herb_01.png` | 128×128 | placeholder | Surrounds instructor & flies into the pot as part of the countdown |
| Spirit herb 2 (golden lotus) | `game/art/objects/waves_herb_02.png` | 128×128 | placeholder | Surrounds instructor & flies into the pot as part of the countdown |
| Spirit herb 3 (ginseng root) | `game/art/objects/waves_herb_03.png` | 128×128 | placeholder | Surrounds instructor & flies into the pot as part of the countdown |
| Spirit herb 4 (spirit berry) | `game/art/objects/waves_herb_04.png` | 128×128 | placeholder | Surrounds instructor & flies into the pot as part of the countdown |
| Teleport portal (frame 1) | `game/art/objects/waves_portal_01.png` | 256×256 | placeholder | 1-second monster spawn portal opening |
| Teleport portal (frame 2) | `game/art/objects/waves_portal_02.png` | 256×256 | placeholder | 1-second monster spawn portal swirling |
| Teleport portal (frame 3) | `game/art/objects/waves_portal_03.png` | 256×256 | placeholder | Portal flash right as the monster winks into existence |
| Ground jumping monster (frame 1) | `game/art/objects/waves_enemy_ground_01.png` | 256×256 | placeholder | Slow-moving ground enemy crouched / landing |
| Ground jumping monster (frame 2) | `game/art/objects/waves_enemy_ground_02.png` | 256×256 | placeholder | Slow-moving ground enemy mid-jump |
| Fast flying monster (frame 1) | `game/art/objects/waves_enemy_flying_01.png` | 256×256 | placeholder | Fast-moving flying enemy wings up (spawns less often) |
| Fast flying monster (frame 2) | `game/art/objects/waves_enemy_flying_02.png` | 256×256 | placeholder | Fast-moving flying enemy wings down |
| Monster defeat burst | `game/art/objects/waves_enemy_defeat.png` | 256×256 | placeholder | Banish flash when a pod kills a monster |
| Purifying pill success (frame 1) | `game/art/objects/waves_pill_success_01.png` | 384×384 | placeholder | Pill emerging from cauldron once the last monster falls |
| Purifying pill success (frame 2) | `game/art/objects/waves_pill_success_02.png` | 384×384 | placeholder | Purifying pill rising with golden rays |
| Purifying pill success (frame 3) | `game/art/objects/waves_pill_success_03.png` | 384×384 | placeholder | Purifying pill complete celebration frame |
| Instructor heart (full) | `game/art/objects/waves_heart_full.png` | 128×128 | placeholder | Full heart displayed above the instructor (3 total) |
| Instructor heart (empty / lost) | `game/art/objects/waves_heart_empty.png` | 128×128 | placeholder | Empty cracked heart after a monster hits the instructor |
| Stage 7 Title Card | `game/art/ui/pod_arena_waves_title_card.png` | 800×600 | placeholder | Shown on the mini-game intro screen |
| Stage 7 Menu Icon | `game/art/ui/pod_arena_waves_icon.png` | 400×300 | placeholder | Shown on the Free Play menu card |

## Stage 8 — Giant Monster Boss Fight (G12b)

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Boss chamber background | `game/art/background/boss_arena_bg.png` | 1920×1080 *(3840×2160 final)* | placeholder | Corrupted wuxia temple chamber with left/right pillars framing the central 3×3 grid |
| Giant monster boss (idle) | `game/art/objects/boss_monster_idle.png` | 640×420 | placeholder | Giant monster looming above the 3×3 grid |
| Giant monster boss (attacking) | `game/art/objects/boss_monster_attack.png` | 640×420 | placeholder | Giant monster channeling Row/Column Qi waves or summoning minions |
| Giant monster boss (roaring) | `game/art/objects/boss_monster_roar.png` | 640×420 | placeholder | Giant monster roaring when spitting out the pill (Phases 1 & 2) or on defeat |
| Giant monster boss (stunned / pill clash) | `game/art/objects/boss_monster_stunned.png` | 640×420 | placeholder | Giant monster staggered open-mouthed while players mash to feed it the Purifying Pill |
| Peaceful giant player character | `game/art/objects/boss_monster_peaceful.png` | 512×512 | placeholder | Purified giant friendly blob after the 3rd Purifying Pill works |
| Moving Qi Node (Phase 1) | `game/art/objects/boss_qi_node.png` | 192×192 | placeholder | Single-hit drifting Qi Node |
| Armored Qi Node (Phases 2 & 3) | `game/art/objects/boss_qi_node_armored.png` | 192×192 | placeholder | 2-hit armored drifting Qi Node (intact) |
| Cracked Qi Node (Phases 2 & 3) | `game/art/objects/boss_qi_node_cracked.png` | 192×192 | placeholder | 1 HP remaining after 1st hit (regenerates armor after 5s in Phase 3) |
| Qi Node break burst | `game/art/objects/boss_qi_node_break.png` | 192×192 | placeholder | Shatter flash when a Qi Node breaks |
| Horizontal Qi wave (Row Attack) | `game/art/objects/boss_qi_wave_h.png` | 512×170 | placeholder | Surging purple Qi flooding an entire row after the 1.5s telegraph |
| Vertical Qi wave (Column Attack) | `game/art/objects/boss_qi_wave_v.png` | 240×512 | placeholder | Surging purple Qi flooding an entire column after the 1.5s telegraph |
| Homing minion (frame 1) | `game/art/objects/boss_minion_01.png` | 192×192 | placeholder | Boss minion drifting toward the closest living pod (frame 1) |
| Homing minion (frame 2) | `game/art/objects/boss_minion_02.png` | 192×192 | placeholder | Boss minion drifting toward the closest living pod (frame 2) |
| Golden Revival Lotus | `game/art/objects/boss_golden_lotus.png` | 192×192 | placeholder | Rare 5-second lotus spawning every 30s in Phases 2 & 3 to revive 1 ghost pod |
| Purifying Cultivation Pill | `game/art/objects/boss_purifying_pill.png` | 256×256 | placeholder | Giant glowing pill shoved into the monster during the mash minigame |
| Stage 8 Title Card | `game/art/ui/pod_arena_boss_title_card.png` | 800×600 | placeholder | Shown on the mini-game intro screen |
| Stage 8 Menu Icon | `game/art/ui/pod_arena_boss_icon.png` | 400×300 | placeholder | Shown on the Free Play menu card |

## Stage 9 — Post-Celebration Basketball Tournament (G13 — 1v1 & 2v2)

| Asset | Path | Canvas Size | Status | Notes |
|---|---|---|---|---|
| Basketball court background | `game/art/background/bball_court_bg.png` | 1920×1080 *(3840×2160 final)* | placeholder | Flat festive wuxia courtyard basketball court with hardwood floor & center line |
| Basketball | `game/art/objects/bball_ball.png` | 128×128 | placeholder | Orange basketball with bold seams; rotates in flight and bounces on rims/floor |
| Left hoop & backboard | `game/art/objects/bball_hoop_left.png` | 256×384 | placeholder | Left-side backboard, stanchion, orange rim & net (defended by Left team) |
| Right hoop & backboard | `game/art/objects/bball_hoop_right.png` | 256×384 | placeholder | Right-side backboard, stanchion, orange rim & net (defended by Right team) |
| Steal lunge flash arc | `game/art/objects/bball_swipe_fx.png` | 192×192 | placeholder | Quick swipe FX drawn when a defending pod taps Shoot to lunge-steal the ball |
| Basketball 1v1 Title Card | `game/art/ui/pod_basketball_1v1_title_card.png` | 800×600 | placeholder | Shown on the Basketball 1v1 intro screen |
| Basketball 1v1 Menu Icon | `game/art/ui/pod_basketball_1v1_icon.png` | 400×300 | placeholder | Shown on the Free Play menu card for 1v1 |
| Basketball 2v2 Title Card | `game/art/ui/pod_basketball_2v2_title_card.png` | 800×600 | placeholder | Shown on the Basketball 2v2 intro screen |
| Basketball 2v2 Menu Icon | `game/art/ui/pod_basketball_2v2_icon.png` | 400×300 | placeholder | Shown on the Free Play menu card for 2v2 |
