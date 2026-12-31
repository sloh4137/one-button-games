# Game Plan: Godot Project, Art Pipeline, Input and Mini-games

## Context
This plan covers the **game** half of the project: the Godot 4.x project under `game/`. It builds on:
- `plans/one-button-party-plan.md`: the overall project, and the `ButtonHub` / `Players` design (Section 4).
- `plans/controller-plan.md`: the pods → receiver → `bridge.py` → UDP `127.0.0.1:4242` pipeline. M7 there is where it hands off to Godot.

**Goals for this plan:**
1. A clean way for you to **draw every art asset in Affinity by Canva** (exporting SVGs—plus PNGs where desired—in a **loose, sketchy style**) and get it into the game with almost no friction, including a script that splits a single multi-layer SVG into per-frame files automatically.
2. **A cohesive 9-stage wuxia cultivation-school lineup** (from `plans/minigames-notes.md`), reachable from a **global menu** (free play) and playable in order via **story mode** (cultivation training → monster threat → boss battle → celebration basketball).
3. **Keyboard testing that matches the real hardware exactly**, so nothing behaves differently on party day.
4. **Split-screen layouts that scale from 1 to 32 players** (or as many as there are controller buttons)—used both in gameplay (per-player rows/grid or per-pod sub-windows) **and in each mini-game's Ready Check** so every player sees their exact screen spot before the round begins.
5. A **Bluetooth gamepad as the host controller**, separate from the player buttons. It drives menus and can also take part in games. On the keyboard it uses **arrow keys, Enter and Backspace only**, which no player key ever uses.
6. **No character selection:** players get a random color, players on the same pod share a hat, and the host can rearrange colors and hats on the **join screen** at the start of the party.
7. **One running scoreboard** shown after every mini-game, with Mario Kart-style points.
8. **Clear placeholders first, one big polish milestone at the end:** every mini-game is built and tuned with unmistakable placeholder art inside `game/art/`, draft descriptions, and synthesized beeps; **all final art, mini-game descriptions, and music/real audio land together in one big final milestone at the end**.
9. **Artistic Director workflow:** you are the Artistic Director for every gameplay, feel, visual, and design decision in each mini-game—open design questions are confirmed with you rather than assumed.
10. **Party day: Saturday, January 17, 2027** (probable). The schedule is in Section 8.

**Decisions so far:**

| Topic | Decision |
|---|---|
| Host controller | Bluetooth gamepad (keyboard: arrows / Enter / Backspace) |
| Art & placeholders | **Affinity by Canva** (SVGs + PNGs, loose sketchy style), saved to Google Drive and downloaded locally. A script (`split_svg_layers.py`) splits a single multi-layer SVG into individual frame SVGs. During development, **all generated placeholder art goes into `game/art/` as unmistakably labeled placeholders** so nothing is missed later |
| Final polish milestone | **All final art, final mini-game descriptions (`title`, `tagline`, `how_to_play`, story text), and music/real SFX happen in one big milestone at the very end** |
| Creative direction | **User is the Artistic Director** for all gameplay, camera/visibility, scoring, pacing, and visual decisions in every mini-game |
| Display | TV, players sitting fairly close |
| Theme & story | **Wuxia training in a cultivation school** — 9-stage story sequence across Runner (complete!), Rhythm, Reaction, Flappy Sword Flying, 4-player Pod Arena Fighter (3 modes), and Pod Basketball |
| Ready check layout | **Matches the mini-game's actual split-screen / sub-window layout** so where a player confirms "Ready" is the exact spot they occupy when the game starts |
| Title screen preview | **Every mini-game must have its own live looping gameplay demo** (using real game visuals + a clear visual button-press cue showing *when* to tap, hold, or wait) mounted in `MinigameShell`'s How-to-Play screen |
| Identity | Random color per player, hat per pod (the whole pod changes together), host can rearrange both |
| Joining | Only players who press their button join. Games that need full pods only include pods where all 4 players joined |
| Scoring | One running scoreboard after each mini-game. Mario Kart-style: the points pool grows with the player count, and 1st gets a clear bonus over 2nd |
| Party date | January 17, 2027 (probable) |
| Audio | Generated notes during development: each player has a note in the game's scale (default C major), flag for per-player vs. per-pod notes; real sound and music in the final polish milestone |

---

## 1. Art pipeline: Affinity by Canva (SVG & PNG)

### Do Affinity files need converting to sprites?
**Almost not at all.** Godot reads **SVG** and **PNG** files directly, and an animation in Godot is just a list of individual frame files. So:
- **No sprite sheets are needed.** Each animation frame is its own `.svg` (or `.png`), and Godot uses them as-is.
- **SVGs stay razor-sharp at 4K (and any zoom)** because Godot rasterizes vector SVGs cleanly at import time without upscaling blur.
- **Single-SVG layer splitting (no more exporting frames one by one!):** instead of tediously exporting each SVG frame manually in Affinity, put every frame (or every hat/prop variant) as its own named top-level layer/group inside **one Affinity document**, export **one single SVG** containing all layers, save it to Google Drive, download it onto this computer, and run `game/tools/split_svg_layers.py`. The script splits each top-level layer (`id` / Affinity's `serif:id`) into its own standalone `.svg` file (preserving the `viewBox`, shared `<defs>`, gradients, and optional shared layers like a static base).
- **Re-exporting under the same file name updates the game automatically.** No code or scene changes.
- `game/tools/build_animations.gd` turns a folder of frames named like `blob_run_01.svg, blob_run_02.svg…` into a ready-to-use `SpriteFrames` resource. Adding or updating a frame becomes: export one SVG → run `split_svg_layers.py` → click rebuild.

### Affinity settings
- **Canvas size / artboard:** use the target dimensions in the size table below (e.g. `512×512` for characters, `256×256` for hats, `3840×2160` for full-screen backgrounds). Even for SVGs, matching the template artboard keeps pivots, ground lines, and scale consistent across frames.
- **Background:** transparent background (hide any template/reference layer before export, or prefix guide layers with `_` so `split_svg_layers.py` skips them automatically).
- **Brush / stroke:** pick **one** consistent sketchy/ink stroke weight per asset type and draw lines **thicker than feels natural**—thin lines vanish when 32 players shrink onto a split-screen grid.
- **Layer naming for auto-splitting:** name each top-level frame/asset layer in Affinity after its output filename (e.g., `blob_run_01`, `blob_run_02`, `hat_crown`). Any layer prefixed with `_` (like `_template` or `_guide`) is ignored by `split_svg_layers.py`; any layer prefixed with `+` (if needed) can be merged into every exported frame.

### The tinting trick (one character drawing → every player color)
Godot's `modulate` **multiplies** colors: white becomes the player's color, black stays black, gray becomes a darker shade.
- Draw the character with **dark outlines** and **white or light-gray fills**. In the game, each player's copy is tinted to their color automatically.
- Anything that should **not** be tinted (eyes, mouth) goes on a **separate layer, exported as its own SVG/PNG**. In the game it's a child sprite with no tint.
- **Hats are separate drawings too**, attached to a "hat point" on the character (see 3e). Each hat is drawn in its own colors and never tinted, so hats stand out from the body color.
- So a character frame is: `body` (tinted) + `face` (not tinted) + the pod's `hat` (not tinted, shared across all frames).

### Simple animation
- **2–4 frames per action at 8–12 fps** is plenty (with richer loops like 8-frame `run` or 16-frame `dance` wherever you enjoy drawing them!). Current shared character animations: `idle`, `run`, `jump`, `peak`, `fall`, `land`, `flail`, `dance`.
- **Code adds the life:** squash and stretch on jump/land, wobble, bob, flash on hit, particles, screen shake. You draw the poses; tweens do the in-betweens.
- **"Boiling" lines (optional, very on-style):** sketchy games often draw the idle pose 2–3 times nearly identically and cycle them quickly, so the lines shimmer.
- **Keep the anchor fixed:** every frame uses the **same artboard/viewBox**, with the character's feet on the **same ground line** and centered horizontally. Then frames line up in Godot with no fiddling.
- **Hat point:** in every frame, the top of the head should sit near the same spot (the template marks it). Frames where the head moves a lot (e.g. squashing on landing) can be fixed in Godot by nudging the hat per frame.

### Getting files from Affinity → Google Drive → repo
1. In **Affinity by Canva**, keep all frames of an animation (or a set of props/hats) as named top-level layers in one file and export **a single SVG** with all layers visible (or export individual PNGs for painterly backgrounds).
2. Save the exported SVG to **Google Drive** and download it onto this computer.
3. Run `python3 game/tools/split_svg_layers.py <downloaded.svg> --out game/art/<target_folder>` to burst every layer into its own `.svg` file automatically (skipping `_guide` layers).
4. Switch back to Godot (and run `build_animations.gd` if character animation frames changed). Godot re-imports automatically.

### Naming and folders
**All art assets — including every generated placeholder — live under `game/art/`**, organized by asset type and prefixed by mini-game so everything you need to replace is in one place:
```
game/art/characters/blob/run_animation/blob_run_01.svg   # <character>_<animation>_<frame>.svg
game/art/characters/blob/jump_animation/blob_fall_face.svg
game/art/hats/hat_tophat.svg                             # one SVG per hat (10 hats drawn so far)
game/art/background/runner_row_bg.png                    # backgrounds & parallax layers (<game>_bg_<layer>.svg/.png)
game/art/objects/flappy_qi_wall.png                      # obstacles, props, projectiles, rigs, bosses (<game>_<asset>.svg/.png)
game/art/ui/cutting_logs_title_card.png                  # menu icons, title cards, HUD icons, cursor
game/art/story/cutscene_01_intro.png                     # (final milestone) story cutscene art
```
- Lowercase, underscores, two-digit frame numbers for multi-frame animations.
- **Affinity source files stay out of git.** Keep them in Google Drive, which is your backup. Only exported SVGs/PNGs go in the repo. They're small enough that Git LFS isn't needed.

### Sizes (layout units at 1920×1080; "Draw at" is sharp on the 4K TV)
The game lays things out in 1920×1080 **units**, but the party TV is 4K, so every unit is 2×2 real pixels (see 2a). Vector SVGs scale cleanly; matching these artboard sizes (and exporting raster PNGs at 2×) makes art **pixel-perfect at 4K** and keeps scales consistent.

| Asset | On-screen size (layout units) | Artboard / Draw at |
|---|---|---|
| Character (shared-screen games, up to 32 on screen) | 80–140 px tall | 512×512 canvas |
| Character (join screen, larger) | ~180 px tall | Same 512×512 art |
| Hat | ~40% of character width | 256×256 canvas |
| Full-screen background | 1920×1080 | **3840×2160** (native 4K) |
| Split-screen lane background | 640×360 lane (see Section 5) | 1280×720 |
| Props, obstacles | 40–200 px | 256×256 or 512×512 |
| Mini-game title card / menu icon | 400×300 | 800×600 |
| UI pieces (cursor, swatches, frames) | Varies | 2× the on-screen size |

- In Godot, turn on **mipmaps** for art (import setting) and set the default canvas texture filter to **Linear Mipmap**. At 32 players, and on screens smaller than 4K, sprites get drawn smaller than their source, and without mipmaps they shimmer.

### Templates (built in G1)
Template PNGs/SVGs exist in `game/art/templates/` per asset type: canvas size, ground line, center line, hat point, a "safe area" box, and a character silhouette for scale. Import them into Affinity as a locked `_template` bottom layer (prefixed with `_` so `split_svg_layers.py` ignores it automatically).

### Placeholder-first rule (strict `game/art/` policy)
Every mini-game is built and playtested first with **unmistakable placeholder art saved directly into `game/art/`**, never silent code-drawn boxes or untextured `ColorRect`s that could be forgotten later:
1. **Always generate clear placeholder PNGs into `game/art/`** (`game/art/background/`, `game/art/objects/`, `game/art/ui/`, etc.) using the boxed, high-contrast `"PLACEHOLDER"` + asset name/size style established by `game/tools/generate_runner_placeholders.py`.
2. **Scenes load those placeholder files as real `Texture2D`s**, so replacing a placeholder in the final milestone is overwriting the PNG (or updating to the matching SVG path) under `game/art/`.
3. **Never overwrite existing art by default:** placeholder generator scripts must skip files that already exist unless `--force` is passed, so your Affinity exports can never be clobbered.
4. **Track every asset in `ART.md`:** each mini-game folder gets an `ART.md` checklist listing every image path under `game/art/`, its canvas size, and its status (`placeholder` / `sketch` / `final`).
5. **Draft descriptions are placeholders too:** during development, `info.tres` (`title`, `tagline`, `how_to_play`) uses clear draft text so all final descriptions are polished together in the final milestone (Section 9).

### Artistic Director workflow
You act as the **Artistic Director** for all gameplay, feel, pacing, visual direction, and design choices in every mini-game:
- **Before implementing a mini-game**, open design decisions (e.g. camera/visibility for 32 players, scoring vs. elimination rules, aiming controls, pod role assignment, difficulty curve) are surfaced to you for a decision rather than silently assumed.
- **During playtesting**, you direct tuning, juice, and rule changes before moving on to the next mini-game.
- **Final art, descriptions, and music wait until the end:** gameplay milestones focus purely on making every game fun and solid with clear placeholders and scale beeps.

### Fonts and sound
- **Fonts:** a bold, hand-drawn-looking font with a free license (`SourGummy` under `game/art/fonts/`), or hand-letter the title cards in Affinity. That suits the sketchy style.
- **Sound during development: generated beeps.** `sfx.gd` synthesizes short tones in code (with `AudioStreamGenerator`), so no sound files are needed while building gameplay. **Every player has their own musical note in the current scale**, so 32 players pressing sounds like music rather than noise. See "Player notes" below.
- **Music & real SFX:** added together in the **final polish milestone** (G16), swapping/layering into `sfx.gd` and adding per-game/menu/boss music tracks.

### Player notes (musical beeps)
Each player's button press plays **their note** in a **scale** (e.g. C major). The scale can change per game, and a flag chooses how notes are handed out, so you can test both ways.

**Scales** (`core/music_scale.gd`, a small Resource: a root note + a list of steps):

| Preset | Steps from the root (semitones) | Feel |
|---|---|---|
| Major | 0 2 4 5 7 9 11 | Bright, the default (C major) |
| Natural minor | 0 2 3 5 7 8 10 | Tense or spooky |
| Major pentatonic | 0 2 4 7 9 | Can't sound wrong: any mix of notes is pleasant |
| Minor pentatonic | 0 3 5 7 10 | Same, moodier |
| Blues | 0 3 5 6 7 10 | Playful |
| Mixolydian | 0 2 4 5 7 9 10 | Upbeat, folky |
| Whole tone | 0 2 4 6 8 10 | Dreamy |

- The root can be any of the 12 notes (C, C#, D, …), so "D minor pentatonic" is just a root + a preset.
- **Per game:** `MinigameInfo.scale` picks the scale (blank = the party default, C major). The shell switches scales when a game starts, and back for menus and the scoreboard.
- **Pitch math:** a note's MIDI number is `root + steps[degree % L] + 12 × octave`, where L is the number of notes in the scale, and its frequency is `440 × 2^((midi − 69) / 12)` Hz.
- **Players keep their *position* in the scale, not a fixed pitch.** E.g. "3rd note of the scale, middle octave." When the scale changes, everyone keeps their place, so the same chord shapes carry over between games.

**The flag: `note_mode`** (in `settings.gd`)

| Mode | Who gets which note | Example in C major |
|---|---|---|
| `PER_PLAYER` *(default)* | Each player gets the next note of the scale as they join. After the last note of the scale, it starts again one octave higher, so some players share a note in different octaves | Players 1–7: C4 D4 E4 F4 G4 A4 B4. Players 8–14: C5 … B5 |
| `PER_POD` | **Pod-mates share one note**, each in a different octave (by button position on the pod). Each pod gets the next note of the scale | Pod 1: C4 C5 C3 C6. Pod 2: D4 D5 D3 D6. Pod 3: E4 E5 E3 E6 |

- **Octave order:** octaves are used in the order **4, 5, 3, 6** (middle first, then up, down, up). That keeps the first players in a comfortable middle range, and it all stays between about 130 Hz and 2,000 Hz, which TV speakers handle well. After 4 octaves, notes repeat exactly (only with more players than scale notes × 4, e.g. 29+ players in C major).
- **More pods than notes:** in `PER_POD`, pod 8 in a 7-note scale wraps around to pod 1's note (and pods 6–8 do in a 5-note pentatonic). Their hats still tell them apart.
- **Switching modes:**
  - Set it in `settings.gd`, or change it live with **F5** (dev builds) to hear both on the join screen.
  - The host can also switch it from the menu's settings page at the party.
  - A game can override it with `MinigameInfo.note_mode` (blank = use the global setting). E.g. a team game might always use `PER_POD`.
- **Saving:** the note positions are saved with the player identities (Section 4e).
- **Debug overlay (F3)** shows each player's current note name (e.g. "E5").
- **Host player:** gets the root note two octaves up, so it's always recognizable.

**How it sounds:**
- **Tone:** a soft square or triangle wave with a ~5 ms fade-in (no clicks) and a ~150 ms fade-out.
- **API:**
  - `Sfx.play_note(pid)` for a press.
  - `Sfx.note_on(pid)` / `Sfx.note_off(pid)` for games where holding the button **sustains** the note (e.g. a long jump in the runners).
  - `Sfx.play_degree(degree, octave)` for game sounds.
- **Voice limit:** at most ~12 notes play at once. If the same note is already playing, it restarts instead of stacking, and the oldest note is cut first when the limit is hit.
- **Game sounds stay in key:** the countdown, hits and jingles use the current scale too.
  - Countdown: root, root, root, then the 5th an octave up for "GO".
  - Winner jingle: a quick run up the scale.
  - Hit or stumble: the low root with a downward pitch slide.
- **Join screen:** pressing your button plays your note, which helps players find themselves (and learn "their" note).

---

## 2. Project structure
```
game/
├── project.godot
├── autoload/
│   ├── button_hub.gd        # all input sources → slots 0–31 (controller-plan M7) + host actions
│   ├── players.gd           # slot → player identity (color, hat, number), active/joined, bots
│   ├── scoreboard.gd        # the running scoreboard (totals across the whole party)
│   ├── game_manager.gd      # flow: boot → join → menu → playlist → results → scoreboard → menu
│   ├── minigame_registry.gd # list of all mini-games (an explicit list, see Section 4)
│   └── sfx.gd               # generated notes/beeps in the current scale, with a voice limit
├── core/
│   ├── music_scale.gd       # Resource: root note + scale steps (major, pentatonic, …)
│   ├── minigame.gd          # base class every mini-game extends
│   ├── minigame_info.gd     # Resource: title, scene, player limits, layout, how-to-play
│   ├── playlist.gd          # Resource: ordered list of mini-games (free play = 1 entry; story = many)
│   ├── split_screen.gd      # grid of per-player cells, 1–32+
│   ├── character.tscn       # the shared character: tinted body + face + hat
│   ├── minigame_shell.tscn  # wraps every game: how-to-play → ready check → countdown → game → results
│   └── ui/                  # host cursor, countdown, results, scoreboard, pause menu
├── scenes/
│   ├── boot/                # loads settings, starts listening for UDP
│   ├── tester/              # button tester (build first, also the party-day hardware check)
│   ├── join/                # join + "character select" screen (Section 3f)
│   ├── menu/                # main menu + mini-game picker (host controller only)
│   └── scoreboard/
├── minigames/
│   ├── runner/              # Story #1: Training Montage (runner_rows/) + optional hurdle_race/, shared/, ART.md
│   ├── rhythm/              # Story #2 (cutting_logs/) & Story #4 (cultivating_qi/), shared/ beat engine, ART.md
│   ├── reaction/            # Story #3: blocking_arrows/ (reaction cue game), ART.md
│   ├── flappy_sword/        # Story #5: Flying swords + monster roar + purple Qi walls, ART.md
│   └── pod_platformer/      # Shared 4-player pod rig (shared/) + Story #6–8 (arena_pvp/, arena_waves/, arena_boss/) + Story #9 (basketball/), ART.md
├── story/                   # Wuxia cultivation-school playlist + cutscene/dialogue transitions
├── art/                     # ALL art & unmistakable placeholder PNGs (characters/, hats/, background/, objects/, ui/, story/, templates/)
├── tools/                   # editor/dev helpers (build_animations.gd, split_svg_layers.py, generate_*_placeholders.py, test_*_checks.py)
```

**Godot settings:**
- **Version:** pin one Godot 4.x version (latest stable when G0 starts) on both the Mac and the party PC.
- **Display:** base resolution **1920×1080**, stretch mode **`canvas_items`**, aspect **`expand`**, fullscreen in the exported build. See 2a for why this is the right setup for a 4K TV.
- **Language:** GDScript only, with static typing (`var x: int`), so you get better errors while learning.

### 2a. Resolution: works on any screen, sharp on the 4K TV
There are two different "resolutions":
- **Base (design) resolution:** the coordinate system you build in. All positions, sizes, speeds and font sizes use it. **Keep it at 1920×1080.**
- **Output resolution:** the real pixels on the screen. That's 3840×2160 on the party TV, and whatever the screen is anywhere else.

With stretch mode **`canvas_items`**, Godot **draws everything at the real output resolution**: on the 4K TV, text, shapes and art are drawn with 3840×2160 pixels. It isn't a 1080p image blown up. The 1920×1080 numbers are just units, and 4K is exactly 2× in each direction. So:
- **Sharp at 4K:** fonts are always crisp, and art is crisp as long as it was drawn at 2× (the size table in Section 1 already does that).
- **Works everywhere:** a 1080p monitor, the Mac's Retina screen or a 16:10 laptop all show the same layout. `expand` adds a little extra space on non-16:9 screens instead of black bars, so UI is anchored to edges and corners.

**Could the base be 3840×2160 instead?** It would work, but it gains nothing: the output looks identical, while every number doubles and the editor's 2D view gets unwieldy. Keep 1080p units, 4K art.

**Things that do need care at 4K:**
- **Split-screen viewports (G6):** a `SubViewport` renders at its own pixel size. If its size follows the 1080p units, its contents are rendered at a quarter of the pixels and stretched, which looks soft at 4K. `SplitScreen` must size each `SubViewport` in **real screen pixels** (cell size × the window's scale factor, 2× on the TV) and zoom the lane camera to match. G6 checks this with a screenshot at 4K.
- **Performance:** 4K has 4× the pixels of 1080p. Simple 2D is usually fine, but 32 split-screen viewports at 4K on integrated graphics may not be. **Benchmark at 4K on the party PC in G6.** The fallback is rendering lanes at half resolution, which still looks good in a 480×135 row.
- **Windows display scaling:** 4K screens are often set to 150–200% scaling in Windows. Godot handles this (`display/window/dpi/allow_hidpi` is on by default), and fullscreen still gets the full 3840×2160. Confirm it in the party PC rehearsal.
- **The TV itself:**
  - Turn on the TV's **Game mode**. Without it, TVs can add 50–100 ms of delay, which you'd feel in the runner games.
  - Turn off **overscan** (often called "Just Scan", "Screen Fit" or "Fit to screen"), or the edges of the screen are cut off.
  - Check the PC outputs **4K at 60 Hz** over HDMI 2.0 or better. Older cables and ports drop to 30 Hz, which feels sluggish.
- **Testing without a 4K screen:** the Mac's Retina display is already high-resolution, so it's a good preview of sharpness. A dev-only key (F12) saves a screenshot rendered at 3840×2160 so you can inspect art at full size.

---

## 3. Input and players

### 3a. Two kinds of input that never mix
| | Player buttons (slots) | Host controller |
|---|---|---|
| **Who** | Up to 32 players, one button each | You (or whoever runs the party) |
| **Hardware** | Pods → bridge → UDP (controller plan) | **Bluetooth gamepad** |
| **Dev keyboard** | 32 letter/number keys (3c) | **Arrow keys, Enter, Backspace** (3b) |
| **Code sees** | `Players.player_pressed(pid)` and `is_held(pid)` | `host_up/down/left/right/confirm/back` actions |
| **Used for** | Playing games, joining | Menus, join-screen editing, pause, skip/restart, and optionally playing |

Player buttons arrive over UDP, not as Godot input events, so they **physically cannot** trigger a menu. The keyboard is the only place the two could overlap, and the key layout below keeps them apart.

### 3b. Host controller (Bluetooth gamepad)
- **Godot input actions** (Project Settings → Input Map):

| Action | Keyboard | Gamepad |
|---|---|---|
| `host_up` / `host_down` / `host_left` / `host_right` | Arrow keys | D-pad + left stick |
| `host_confirm` | Enter, keypad Enter | A (bottom face button) |
| `host_back` | Backspace | B (right face button) |

- **Lock down Godot's built-in UI actions:** by default `ui_accept` also fires on **Space**, and `ui_cancel` on Escape. Edit the `ui_up/down/left/right/accept/cancel` actions so they contain **only** the host inputs above. Then Godot's built-in menu navigation can only ever be driven by the host.
- **Pause:** pressing `host_back` during a game opens the pause menu (Resume / Restart / Skip / Quit to menu). Nothing else is needed, so the host uses exactly 6 inputs.
- **Host as a player (optional per game):** if a game allows it, the host appears as an extra player in a **virtual slot** (`HOST_SLOT = 32`, after the real buttons). During play, their one button is **`host_confirm`** (Enter / A). Games can't tell the host apart from any other player.
- **Which device is the host:** players don't use gamepads, so **any connected gamepad is the host**. No identification screen is needed.
- **Bluetooth notes:**
  - Pair the gamepad with the **party PC** ahead of time, and test it in the exported Windows build, not just on the Mac.
  - Bluetooth adds a little delay. That's fine for menus, and fine for the host playing casually.
  - Bring a **USB cable** for the gamepad as a backup (most Bluetooth pads also work wired), plus spare batteries or a charger.
  - **Close Steam** at the party: Steam Input can take over gamepads.
  - If the gamepad disconnects, the game **pauses automatically** and shows "Host controller disconnected." The keyboard keeps working as host meanwhile.
  - Bluetooth and the ESP-NOW pods both use 2.4 GHz radio. This normally coexists fine, but run the controller plan's M8 soak test with the gamepad connected.
- **Dev-only keys:** `F1`–`F12` for debug tools (bots on/off, debug overlay, jump straight to a mini-game, etc.). They're in neither set and are switched off in the party build.

### 3c. Player keys on the keyboard (now also in controller-plan M7)
Four rows of 8 keys, laid out so **every group of 4 keys is one pod**. That makes keyboard tests of things like "pod 3 died" or "hats per pod" match the real hardware exactly:

| Keys | Pod | Slots |
|---|---|---|
| `1 2 3 4` | 1 | 0–3 |
| `5 6 7 8` | 2 | 4–7 |
| `Q W E R` | 3 | 8–11 |
| `T Y U I` | 4 | 12–15 |
| `A S D F` | 5 | 16–19 |
| `G H J K` | 6 | 20–23 |
| `Z X C V` | 7 | 24–27 |
| `B N M ,` | 8 | 28–31 |

- Keys next to Enter and Backspace (`9 0 - = O P [ ] ; ' . /`) are deliberately unused, so a fumbled key can't be mistaken for the host.
- Use **physical key codes** (`event.physical_keycode`) so the layout works with any keyboard language.
- Ignore key repeat (`event.is_echo()`).
- A laptop keyboard can only report a limited number of keys held at once, so keyboard testing is good for 1–6 simultaneous players. Use bots and `bridge.py --fake 8` for 32-player tests.

### 3d. Four ways to test, all the same to the game
1. **Keyboard:** player keys + host keys (above).
2. **Bots:** `Players` fakes presses for N players. Each mini-game can supply a smarter bot (e.g. a runner bot that jumps near obstacles) by overriding `bot_think(pid)`; otherwise bots press randomly.
3. **`bridge.py --fake 8`:** realistic UDP traffic with no hardware attached.
4. **Real pods + gamepad:** party-day setup.

Any mix of these can run at once. A **debug overlay** (F3) shows, per slot, which source is pressing it (keyboard / UDP / bot), plus pod status dots.

### 3e. Player identity: random color + pod hat + number
There's no character selection. Each player is the same character, distinguished by:
- **Color:** randomly assigned from a palette of about **12 strong, clearly different colors** that read well on a TV.
- **Hat:** **one hat per pod**, so the 4 players on a pod all wear the same hat. That's 8 hats for 8 pods (draw a couple of spares so the host has choices). Players can spot their pod-mates at a glance, and it doubles as the **team** marker for team games.
- **Number:** slot + 1 (1–32), shown small under the character for when things get confusing.

**Rules that keep everyone distinguishable:**
- **Within a pod, colors are always different.** Since pod-mates share a hat, their color is what tells them apart.
- **Hat + color together is unique.** Two players on different pods can share a color, because their hats differ.
- **Each pod has a different hat.**

**Random assignment:** when a player joins, they get a random color not already used in their pod. When their pod first appears, it gets a random hat not used by another pod. Both are random, so every party looks a little different.

The identity lives in `Players` and lasts the whole party (saved with the scoreboard, Section 4e). Every game, the scoreboard and the results screens use the same `character.tscn`, so a player always looks the same.

### 3f. Join screen ("character select")
This is the first screen at the start of the party. Two things happen at once: **players join**, and the **host tidies up colors and hats**.

**Layout:**
```
┌───────────────────────────────────────────────────────────────────┐
│  PRESS YOUR BUTTON TO JOIN!                                       │
│                                                                   │
│  Pod 1 [🎩]  (1)  (2)  (3)  (4)     Pod 5 [👑]  (17) (18) (19) (20)│
│  Pod 2 [🧢]  (5)  (6)  (7)  (8)     Pod 6 [🎓]  (21) (22) (23) (24)│
│  Pod 3 [⛑]  (9)  (10) (11) (12)    Pod 7 [🪖]  (25) (26) (27) (28)│
│  Pod 4 [🎀]  (13) (14) (15) (16)    Pod 8 [🎉]  (29) (30) (31) (32)│
│                                                                   │
│  Colors: ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ ■ ■      Hats: 🎩 🧢 ⛑ 🎀 👑 🎓 🪖 🎉 …   │
│                                          Host: [Start party ▶]    │
└───────────────────────────────────────────────────────────────────┘
```
- **One spot per slot, grouped by pod.** Each spot starts as an empty outline. Pressing your button makes your character pop in (with a beep). Pressing again makes it jump and beep, so people can find themselves. Pods with no joined players stay faded.
- **Only players who press join.** A slot nobody presses stays empty and is never added to games, the scoreboard or bot fill-ins.
- **Full-pod indicator:** when all 4 players of a pod have joined, the pod's frame lights up with a "FULL POD" check mark. Pods with 1–3 players show "2/4" and so on. This matters because some games need complete pods (see 4a, `needs_full_pods`). The host can see at a glance which pods are missing someone.
- **Layout follows the hardware:** 5 pods show 20 spots, 8 pods show 32. The pod list comes from the pods the bridge actually reports, plus any keyboard or bot activity.
- **Late joins:** players can also join later from the menu (a "Join" option shows the same screen). That's also how a pod gets completed later.

**Host editing (pick up and drop):**
- The host moves a **cursor** with the D-pad or arrows across characters, color swatches, hats and the Start button.
- **Press A / Enter** on something to **pick it up**. It follows the cursor. Move to the target and **press A / Enter again to drop** it. Press **B / Backspace** to cancel.
- **Holding** A while moving and **releasing** over the target also works, so it feels like dragging.
- **All four directions work:**

| Pick up | Drop on | Result |
|---|---|---|
| A character | A color swatch | That player gets that color |
| A color swatch | A character | Same as above |
| A character | A hat | That player's **whole pod** gets that hat |
| A hat | A character (or the pod's hat icon) | Same as above |

- **Swaps keep the rules intact (3e):**
  - Giving a player a color that a **pod-mate** already has **swaps** their colors.
  - Giving a pod a hat that **another pod** already has **swaps** the two pods' hats.
  - Both swaps animate, so it's clear what happened.
- **Optional extra:** "Shuffle" buttons (all colors / all hats) for a quick re-roll.
- **Start party:** the host moves to **Start party** and presses A. It's only enabled once at least one player has joined.

### 3g. Pods that disconnect
- If a pod goes silent mid-party, its players stay in the scoreboard and keep their identity. In games, they're treated as not pressing.
- When it comes back, everything resumes as before.
- The pod status dots in the debug overlay (and in the tester) show which pod is down.

---

## 4. Mini-game framework

### 4a. `MinigameInfo` (one `.tres` per game)
| Field | Example | Purpose |
|---|---|---|
| `id` | `"runner"` | Folder name, save data, story playlist |
| `title`, `tagline` | "Mass Runner", "Tap to jump!" | Menu and title card |
| `how_to_play` | "Tap = small jump. Hold = big jump." | Shown before every round |
| `icon`, `title_card` | PNGs | Menu art |
| `scene` | `runner.tscn` | The game |
| `min_players`, `max_players` | 1, 32 | Menu greys out games that don't fit |
| `layout` | `SHARED` / `SPLIT` / `TEAMS` | Which helper the game uses |
| `team_size` | 4 | For `TEAMS` (pods = teams by default, matching hats) |
| `needs_full_pods` | true | Only pods where all 4 players joined can take part. Other players sit this game out (shown as spectators, 0 points that round). The menu shows "3 full pods" and greys the game out if there are too few |
| `min_pods` | 2 | Minimum number of full pods for a `needs_full_pods` game |
| `allows_host_player` | true | Whether the host can join in |
| `scale` | D minor pentatonic | Scale for player notes and game sounds (blank = party default, C major) |
| `note_mode` | `PER_POD` | Override for the note flag (blank = global setting) |
| `round_seconds` | 60 | Default length; 0 means the game decides |

The **registry** is a simple explicit list of these resources. (Scanning folders at runtime is fragile in exported builds, so a list is safer.)

### 4b. The `Minigame` base class (the contract)
```gdscript
class_name Minigame extends Node

signal finished(results: Results)   # a placement for every player

func setup(players: Array[Player], options: Dictionary) -> void  # called before start
func start() -> void                                             # countdown is done, go
func bot_think(pid: int, delta: float) -> void                   # optional smarter bots
```
- Games read input only through `Players` (`player_pressed`, `player_released`, `is_held`, `held_time`).
- `Results` holds a placement for every player (ties allowed). The base class converts placements to points, so scoring is consistent across all games.

### 4c. The shell (every game gets these for free)
`minigame_shell.tscn` wraps every game in the same sequence:
1. **Title card + how-to-play + live gameplay demo:** big text plus a **required mini-game-specific live looping demo** (e.g. `RunnerDemo`, `CuttingLogsDemo`, `CultivatingQiDemo`, and matching live demos for all future mini-games) showing the real visual mechanics alongside an explicit button-press indicator (`TAP!`, `HOLD!`, `WAIT`) so players immediately grasp when to press before Ready Check begins.
2. **Ready check (layout-matched):** `MinigameShell` mounts the mini-game's actual **split-screen / pod sub-window / stage layout** during the Ready Check so every active player confirms "Ready" right inside the **exact cell, row, or lane** where they will play when the countdown finishes. Tapping your button makes your character hop and lights up your slot's "READY!" badge in place; once everyone taps (or the host force-starts), the ready overlay transitions straight into the countdown with zero screen rearrangement.
3. **Countdown:** 3-2-1-GO with beeps directly over the live game layout.
4. **The game.**
5. **Results:** podium for the top 3, everyone's placement, and the points they earned this round.
6. **Running scoreboard** (4e).
7. Hand back to `GameManager`.

### 4d. Playlists: free play now, story later
- `GameManager` always runs a **`Playlist`**: an ordered list of entries `{minigame_id, options, before_scene, after_scene, require_clear}`.
- **Free play:** pick a game from the menu, which creates a 1-entry playlist, then returns to the menu.
- **Story mode (G14):** a hand-made playlist where `before_scene` / `after_scene` are your story cutscenes or dialogue scenes. Entries can set `require_clear = true` (used by Stage 5 **Flappy Sword Flying**, which blocks forward progress in Story Mode until at least one player reaches the end).

### 4e. Running scoreboard and points (Mario Kart style)
**One scoreboard for the whole party**, shown after **every** mini-game, in free play and story mode alike.

**Points formula** (in one place, `scoreboard.gd`, so it's easy to tune):
- With **N** players taking part, the player who finishes in place **r** gets **(N − r + 1)** points, plus a **bonus: +3 for 1st, +1 for 2nd**. Last place still gets 1 point.
- So the **pool grows with the number of players**, and the top of the ranking is steeper, as in Mario Kart: 1st is **3 points ahead of 2nd**, 2nd is 2 ahead of 3rd, and every place after that is 1 apart.

| Players (N) | 1st | 2nd | 3rd | 4th | … | Last | Pool |
|---|---|---|---|---|---|---|---|
| 4 | 7 | 4 | 2 | 1 | | 1 | 14 |
| 8 | 11 | 8 | 6 | 5 | … | 1 | 40 |
| 12 (same as Mario Kart) | 15 | 12 | 10 | 9 | … | 1 | 82 |
| 20 | 23 | 20 | 18 | 17 | … | 1 | 214 |
| 32 | 35 | 32 | 30 | 29 | … | 1 | 532 |

- **Ties:** tied players share the points of the places they cover, averaged and rounded up. E.g. two players tied for 1st of 8 each get (11 + 8) / 2 = 9.5, rounded up to 10.
- **Team games:** a team counts as a tie across all its members' places. E.g. 2 teams of 4 (N = 8): the winning team covers places 1–4, so each member gets (11 + 8 + 6 + 5) / 4 = 7.5, rounded up to 8. The losing team covers places 5–8, so each member gets 3.
- **Players who sit a game out** (not in a full pod for a `needs_full_pods` game, or their pod is down) get 0 points that round, and N counts only the players who actually took part.
- **Bigger games give out more points in total (decided):** the gaps between places stay small and fixed (+3 / +2 / +1 at the top, 1 after that) at every player count. A 32-player game simply hands out a bigger pool than an 8-player game.

**Scoreboard screen:**
- Every joined player's character (color + hat) and total.
- Characters **slide into their new rank** while points count up.
- Biggest climber highlighted.
- **Pod totals (optional):** a second row adding up each pod's (hat's) points, for some team rivalry.
- **Host controls:** the host can reset the scoreboard from the menu (with a confirmation).

**Crash safety:** after each game, the scoreboard, player identities and playlist position are saved to `user://`. If the game crashes mid-party, "Continue" restores everything, including who has which color and hat.

---

## 5. Split screen for 1–32 players
`SplitScreen` is a reusable component. **Runner Rows** (Section 6a) is its first user, so it's built before that game.

### 5a. How it works
`SplitScreen` takes a **lane scene** (one player's private copy of the game), the list of players, and a **layout strategy**:

**Strategy `ROWS` (used by Runner Rows):** one wide row per player, **at most 8 rows per column**. When there are more than 8 players, another column is added. Rows are balanced across the columns so they stay as tall as possible, and pod-mates sit next to each other.

| Players | Columns × rows | Row size |
|---|---|---|
| 1–8 | 1 × N | 1920 × (1080 / N), e.g. 1920×135 at 8 |
| 9–16 | 2 × up to 8 | 960 × 135 at 16 |
| 17–24 | 3 × up to 8 | 640 × 154 at 20 |
| 25–32 | 4 × up to 8 | 480 × 135 at 32 |

**Strategy `GRID` (for later games):** cells keep a 16:9 shape and are as large as possible:

| Players | Grid | Cell size |
|---|---|---|
| 2 | 2×1 | 960×540 |
| 4 | 2×2 | 960×540 |
| 8 | 3×3 | 640×360 |
| 16 | 4×4 | 480×270 |
| 20 | 5×4 | 384×270 |
| 32 | 6×6 | 320×180 |

For both strategies:
1. One **`SubViewportContainer` → `SubViewport` → lane** per player (or **one sub-window per pod** for pod-grouped split games like Cutting Logs, where each joined player in the pod owns their own lane inside that shared pod sub-window). Each `SubViewport` gets **its own 2D world**, so physics and objects stay cleanly isolated.
2. Each lane/sub-window is authored at a **fixed height** in game units (e.g. 270 units for a row, 360 for a grid cell). Its `Camera2D` zooms to fit the real cell height, so lane code never cares how many players there are. In `ROWS`, wider rows simply show more of the course ahead. All cells in one layout are the same size, so it's still fair.
3. Each cell is framed in the **player's color (or pod's hat/header)**, with their hat and number clearly marked. When a player is eliminated, their cell/lane greys out and shows their placement.
4. **In-place Ready Check:** `MinigameShell` overlays each player's Ready Check status right onto their actual `SplitScreen` cell/lane before the countdown, so players find themselves once and stay in that exact spot when play starts.
5. Leftover cells show a live leaderboard or the game's logo.

Nothing is hard-coded to 32: the layout is computed from however many players joined (including the host player, if any).

### 5b. Shared-world mode (for games where players interact)
An option for games where players need to see each other: all cells share **one** world, with one camera per player. Use it only when needed, because separate worlds are simpler.

### 5c. Things to watch
- **Readability:** people sit close to the TV, so 135-px-tall rows at 32 players are workable. Keep row visuals simple: one character, chunky obstacles, thick lines, plain background.
- **Performance:** 32 viewports of simple 2D is fine on a typical PC, but **benchmark on the party PC** (G6). If it struggles, render lanes at half resolution (the art scales down).
- **Sound:** lanes beep through the shared `sfx` player, which caps how many sounds play at once.

---

## 6. Mini-game Lineup & Wuxia Story Sequence

**Overarching story theme:** wuxia martial-arts training at a cultivation school—starting with fundamentals, escalating when a giant monster attacks during flying-sword practice, rallying every pod to battle enemies and the boss, and finishing with a celebratory basketball match.

### Story Mode Sequence (9 stages)
Every stage is also individually playable from Free Play via `MinigameRegistry`.

| Stage | Mini-game | Mode | Core Mechanic |
|---|---|---|---|
| **1** | **Runner: Training Montage** (`runner_rows`) *(Complete — G7)* | Individual | Tap = low jump, hold = high jump over obstacles (bushes/trees & wuxia parallax art in G16) |
| **2** | **Rhythm: Cutting Logs** | Individual *(shared pod sub-window)* | One sub-window per pod (same seed for all pods); each player owns a lane, slices logs on synced/staggered beat patterns, avoids bombs (−1 pt), and scores individually |
| **3** | **Reaction: Blocking Arrows** | Individual | Wait for visual + audio cue ("GO!" / incoming arrow), press fast to block; don't jump the gun |
| **4** | **Rhythm: Cultivating Qi** | Individual | Giant shared screen with everyone sitting on individual mats overlooking a stage; tap when converging circles reach center; Qi swirls + `"PERFECT"`/`"GOOD"`/`"BAD"`/`"MISS"` + grimace on miss |
| **5** | **Flappy Sword Flying** | Individual | Jetpack hold-to-rise physics, elimination style; midway a giant monster roars and corrupts walls with purple Qi; blocks Story Mode progress until at least one player reaches the end |
| **6** | **Arena Fighter: Training PvP** | Pods (4/pod) | Fixed-role 4-player pod rig (Left / Right / Jump / Shoot) with auto-aim direction; pods battle each other with charged flying swords |
| **7** | **Arena Fighter: Platform Waves** | Pods (4/pod) | Same pod rig; all pods fight waves of enemies across multiple platforms |
| **8** | **Arena Fighter: Boss Fight** | Pods (4/pod) | Same pod rig; all pods team up against the giant monster (with pod-to-pod collision) |
| **9** | **Post-Celebration Basketball** | Pods (4/pod) | Same pod rig; shoot basketballs with a parabolic trajectory arc preview against other pods |

*(Optional extra outside the 9-stage story: **Hurdle Race** from the original runner spec—deferred/optional so we start directly on Rhythm in G8.)*

> [!NOTE]
> For every game below, open gameplay questions are flagged as **Artistic Director calls** to be confirmed with you before coding that milestone. All generated placeholder textures live under `game/art/` (`background/`, `objects/`, `ui/`) and are listed in each folder's `ART.md`.

---

### 6a. Runner: Training Montage (`minigames/runner/`) — Story #1 *(Individual — Complete in G7)*
Built on the shared runner core (`runner_body.gd`, `course.gd`, `runner_bot.gd`): **tap = small jump, hold = higher jump**, deterministic seeded course so every player faces the exact same obstacles.

- **Runner Rows (G7 — Complete ✅):**
  - **Layout:** `SplitScreen` with `ROWS` strategy (max 8 rows per column, pod-mates grouped together). Ready Check matches the exact `ROWS` layout once upgraded in G8.
  - **Goal:** last runner standing wins (or survive to time limit; survivors tie for 1st).
  - **Full pods:** not needed.
  - **Final art direction (G16):** bushes (low) and trees (high) over a wuxia training-montage parallax backdrop (distant mountains, forests, floating sky islands, clouds), replacing the G7 placeholder PNGs in `game/art/`.
- **Hurdle Race (optional/deferred variant):**
  - One giant shared track with up to 8 staggered lanes (one per pod), stumbles instead of elimination, camera tracking the lead pack with left-edge distance tags for stragglers. Only build if there is spare time after the 9 story games.
- **Sounds:** player note on jump (sustained while holding), downward pitch slide on hit, countdown and fanfare in scale.

---

### 6b. Rhythm Games (`minigames/rhythm/`) — Story #2 & #4 *(Next up — G8, all core design calls locked in)*
Both rhythm games share a common beat clock, note chart format, hit-window grading (`PERFECT` / `GOOD` / `BAD` / `MISS`), visual beat cues, and scale-aware audio feedback in `minigames/rhythm/shared/`.

#### Cutting Logs — Story #2 *(Individual scoring, shared pod sub-windows)*
- **Concept:** slice incoming wood logs with a sword on the beat while avoiding **bombs** mixed into the stream.
- **Layout (decided):** `SplitScreen` with **one sub-window per pod** (e.g. `GRID` of up to 8 pod sub-windows). Inside each pod's sub-window, **each joined player in that pod owns their own individual lane** (up to 4 lanes per pod sub-window) to keep visuals clean and easy to follow at up to 32 players.
- **Scoring & bomb rule (decided):** **score-based** over the round with **individual points** per player (not elimination). Slicing logs on the beat earns points; **hitting a bomb deducts 1 point**. Sharing the pod sub-window is purely for cleaner layout, not forced team scoring.
- **Pattern choreography & seed (decided):** all pod sub-viewports share the **exact same random seed**, so every pod gets the same fair sequence of patterns. Log/bomb streams mix synchronized and staggered beat patterns across the 4 lanes:
  - **All together** (`1 1 1 1` — all 4 lanes on Beat 1)
  - **Top-to-bottom cascade:** `1 2 3 4`
  - **Bottom-to-top cascade:** `4 3 2 1`
  - **Pairs:** `1 1 3 3` and `3 3 1 1`
  - **Alternating:** `1 3 1 3` and `3 1 3 1`
- **Full pods:** **not needed** (`needs_full_pods = false`); a pod with 1–4 joined players simply shows those players' lanes inside its sub-window.
- **Ready check:** uses the exact same pod-sub-window + per-player-lane layout so every player confirms "Ready" in their exact lane before the first beat drops.
- **Placeholder art (`game/art/`):** chopping block/lane strip, intact wood log, sliced log halves, bomb, bomb explosion flash, sword slash arc, beat hit-zone indicator, background, title card & icon.

#### Cultivating Qi — Story #4 *(Individual)*
- **Concept & layout (decided):** **one giant shared screen** where every active player is drawn **sitting** on their own **individual meditation mat**, all overlooking a central **stage**.
- **Rhythm mechanic (decided):** **converging circles** move inward toward each player, and they **tap** their button right as the incoming circle reaches the target circle in the middle of the player (**tap-only** for now, no hold notes).
- **Visual feedback (decided):**
  - **Good / Perfect timing:** little **Qi swirls** appear around the player.
  - **Miss / bad press:** the character **grimaces**.
  - **Floating judgment labels:** small **`"PERFECT"`**, **`"GOOD"`**, **`"BAD"`**, or **`"MISS"`** words pop up right above each player's head.
- **Scoring (decided):** **score-based** over the round (ranked by cumulative timing score).
- **Ready check:** players confirm "Ready" right on their own meditation mat on the shared screen before the countdown starts.
- **Placeholder art (`game/art/`):** sitting character pose + grimace face overlay (or sprite frames), individual meditation mat, central stage + dojo/courtyard background, converging rhythm circle & center target ring, Qi swirl sprites, title card & icon.

---

### 6c. Reaction: Blocking Arrows (`minigames/reaction/`) — Story #3 *(Individual — Complete in G9)*
- **Concept:** each player faces an archery instructor on the right side of their own lane, with a wooden target wall behind them on the left. Each cycle runs: idle → instructor draws bow back → randomized 1–5 s wait → **"GO"** flashes onscreen with an audio cue (no flying arrow path shown, just the instant result).
- **Layout (decided):** `SplitScreen` with `ROWS` strategy—the exact same lane layout and layout-matched Ready Check as Runner Rows (grouped by pod, max 8 rows per column, up to 4×8 for 32 players).
- **Core loop & timing rules (decided):**
  - **5 cycles** per round (3 in practice mode).
  - **Hit window:** **450 ms** (`ReactionRules.DEFAULT_HIT_WINDOW_MS`, tunable via constant or `options["hit_window_ms"]`). Pressing within the window cuts the arrow cleanly into two tumbling halves with `"Hit! XXX ms"`; `"GO"` appears inside each individual lane.
  - **Miss & embedded wall arrows:** missing the window immediately embeds the arrow in the wooden wall behind the player, and **missed arrows stay embedded in the wall across all 5 cycles** so everyone can see their miss count at a glance. Pressing late within **2 seconds** displays `"Miss · XXX ms"`; not pressing at all displays plain `"Miss"`.
  - **False starts:** presses during **idle** are ignored; pressing early during **bow draw** locks the player out of that cycle with `"Early!"` and embeds the arrow in the wall when `"GO"` fires.
  - **Ranking:** most arrows cut (`0–5`), breaking ties by **fastest average reaction time**.
- **Placeholder art (`game/art/`):** lane background, target wall, instructor (`idle` / `draw` / `fire`), intact embedded arrow, cut arrow halves (`front` / `back`), sword slash arc, title card & icon (tracked in `minigames/reaction/ART.md`).

---

### 6d. Flappy Sword Flying (`minigames/flappy_sword/`) — Story #5 *(Individual — Complete in G10)*
- **Concept:** wuxia flying-sword obstacle gauntlet—every player rides a **flying sword** through gaps in vertical walls.
- **Physics & elimination (decided):** **jetpack hold style** (hold button to thrust/rise upward, release to descend) and **elimination style** (hitting a wall eliminates you; ranked by **course distance** traveled—`scroll_x + player_x`, never wall-clock time—and reaching the finish).
- **Layout & fairness (decided):**
  - **2-tier shared sky with borders around each tier + top scenery strip:** a dedicated top sky/mountain scenery band (~15% height) sits above the bordered Top & Bottom tiers so it reads as two groups flying through their own maze of walls while the giant monster looms overhead. When only **1 pod** joins, show a **single tier** beneath the top scenery strip.
  - **Identical wall generation** across both tiers (synced seed/course so both groups fly the exact same maze).
  - **Pod-grouped X columns** in the left portion of each tier (keeping generous right-side lookahead for even the front-most players), with **randomized pod order within each half** every round and a slight per-seat micro-stagger inside each pod so no two players share the exact same X.
  - **Layout-matched Ready Check:** players confirm ready directly inside their exact tier and X column before takeoff.
  - *(No Act 1 right-edge wind gap markers for now—saved as a nice-to-have polish idea.)*
- **Story Mode gate (decided):** in Story Mode, Stage 5 **blocks forward progress until at least one player makes it to the end** (if everyone is eliminated before the finish, Story Mode prompts a retry of Stage 5 instead of advancing to Stage 6).
- **Two-act escalation & story bridge (introduces the Big Bad & Lion Vehicles):**
  1. **Act 1 (Normal training flight):** players weave through ordinary walls (wood/stone/grass walls—grass detail if time permits).
  2. **Mid-round Boss Peek & Reveal:** the **giant monster peeks out from the top scenery strip** for a bit before fully revealing itself with a **roar** (screen shake, roar audio cue, brief safe breathing window so the spectacle doesn't unfairly kill players).
  3. **Act 2 (Corrupted Qi chase → Vehicle Cache finish):** the **giant monster stays onscreen** in the top scenery during the chase while swirling **purple Qi** pours down from it into both tiers to form the incoming corrupted walls, raising the intensity. Survivors who reach the end arrive at the **cache of Chinese lion dance vehicles**, bridging directly into Stage 6!
- **Placeholder art (`game/art/`):** flying sword (under character), normal wall (top/bottom), purple Qi corrupted wall (top/bottom), flowing purple Qi trail/stream, giant monster (peeking / idle / roaring), sky/cloud background layers, tier border frame, finish-line cache of lion dance vehicles (slightly transparent placeholder), title card & icon.

---

### 6e. 4-Player Pod Platformer Suite (`minigames/pod_platformer/`) — Story #6, #7, #8 & #9 *(Pods)*
All four closing story stages share one reusable **4-player cooperative pod rig** (`minigames/pod_platformer/shared/`):
- **Fixed roles per pod (decided — 4 players = 1 shared fighter/vehicle):**
  - **Player 1:** Move Left (hold)
  - **Player 2:** Move Right (hold)
  - **Player 3:** Jump (tap/hold)
  - **Player 4:** Shoot / Aim (hold to sweep an **aiming ray** up and down and charge; release to fire)
- **Aiming direction (decided):** **auto-aim direction**—the shooter automatically faces/aims toward the desired target direction (no double-tap-to-flip needed); holding the button sweeps the vertical angle and charges, releasing fires.
- **Visual rig (decided):** looks like a **Chinese lion dance costume/vehicle overlaid over all 4 characters** (drawn as **slightly transparent placeholder art** for now so all 4 characters remain clearly visible underneath/inside, showing who is driving Left, Right, Jump, and Shoot!), accompanied by floating swords (Arena Fighter) or a basketball (Basketball).
- **Full pods:** `needs_full_pods = true` (decided: partial pods cannot participate and sit out as spectators with 0 points).

#### Shared Arena Fighter Core & 3 Story Variants
- **Floating swords aiming (decided):** each pod starts with **3 floating swords** circling horizontally/slightly tilted around the lion's head (tips matching auto-face direction). Holding Shoot stops circling, shows a sweeping up/down aiming ray, tilts all ready swords along the ray, and highlights the next sword to fire; releasing fires that sword along the ray (playing the shooting-forward animation) and starts a **5-second Qi-forming recharge animation** in that circling slot (0 swords = cannot attack).
- **Stage 6 — Lion Target Arena (G11):** all full pods share one fixed platform arena competing to break scattered targets (`n / 2` targets on the field at a time; breaking plays a break animation and forms a new target some distance away, always high enough to shoot over a grounded stunned pod). Hitting another pod stuns it for **2 seconds**, letting pods jump to body-block rival shots since sword regeneration (5s) takes longer than recovering from stun (2s).
- **Stage 7 — Pill-Refining Platform Waves (G12a):** instructor refines a purifying pill for the giant monster in the center of the arena while 12 surrounding herbs fly one-by-one into the cauldron as the 60s countdown. Waves of slow jumping ground monsters and rarer fast flying monsters teleport in from 12 side portals (1s portal telegraph → wink-in) along pre-set paths toward the instructor. After 60s, spawning stops; killing the last monster freezes everyone and plays the Purifying Pill completion animation. Ranked by most monster kills per pod.
- **Stage 8 — Arena Fighter: Boss Fight (G12b):** all full pods team up on a 3×3 grid platform arena framed by dragon pillars (`[64..1856] × [436..1016]`, 3 bottom-tier + 2 staggered top-tier platforms) with friendly pass-through movement. Three escalating boss attacks: 2s telegraphed Row Qi waves, 2s telegraphed Column Qi waves (escalating to Cross attacks in Phase 2 and Double Row in Phase 3), and homing minions (`# pods / 2`, fixed across all phases). Each pod has 3 hearts; losing all 3 turns the pod into musical ghosts (translucent lion grounded + hovering ghost characters who emit scale notes and music-note-only dialogue bubbles on press); all pods dead triggers a zero-point defeat requiring restart. In Phases 2 & 3, a rare Golden Revival Lotus spawns every 30s for 5s so living pods can shoot it to revive one ghost pod. Pods survive 3 boss attacks per phase to expose escalating moving Qi Nodes (drifting → 2-hit armored → 2-hit healing armored), then shatter them to trigger the Purifying Pill Clash where living players mash buttons to fire music notes into the pill (caps at 80% → roar, 95% → roar, 100% → monster fizzles out into a peaceful giant player character). Co-op victory ranked by pod MVP score.
- **Placeholder art (`game/art/`):** Chinese lion dance vehicle overlay (slightly transparent placeholder), floating sword + fired sword projectile, aiming ray/reticle, arena platforms & ground, normal enemies (1–2 types), giant boss (idle, attack telegraphs, hit, defeated), arena & boss backgrounds, HP bars, title cards & icons.

#### Stage 9 — Post-Celebration Basketball *(Pods)*
- **Concept:** after defeating the big bad, pods celebrate with a competitive basketball game using the exact same 4-player pod rig!
- **Ball aiming & physics:** instead of floating swords and a straight ray, holding the shoot button displays a live **parabolic arc** (auto-oriented toward the target hoop) representing the basketball's trajectory, releasing launches the ball toward the hoops.
- **Placeholder art (`game/art/`):** basketball, hoop/backboard + net, court platforms & background, score clock/indicator, title card & icon.

- **Artistic Director calls (before G11–G13):**
  - **Partial pods:** strictly `needs_full_pods = true` (per existing rule), or allow optional bot fill-in for missing seat(s) in Story Mode so nobody sits out the finale?
  - **Scoring per variant:**
    - **PvP (#6):** KOs / stock lives / damage dealt?
    - **Waves (#7) & Boss (#8):** pure co-op victory (shared points) or individual pod MVP/damage ranking on the Mario Kart scoreboard?
    - **Basketball (#9):** 2-team hoops (pods split into Left vs. Right sides) or free-for-all multi-hoop / central-hoop shootout (each pod scores for itself)?

---

## 7. Milestones
Each milestone is one small, testable vertical slice. **All gameplay milestones (G0–G15) use unmistakable placeholder art in `game/art/`, draft `info.tres` descriptions, and synthesized scale beeps.** All final art, descriptions, and music land together in **G16 (Final Polish Milestone)**.

### G0: Godot project skeleton — ✅ Complete
- Create `game/project.godot` with the folders from Section 2, display settings, texture filter, autoload stubs, and the `.gitignore` entry for `.godot/`.
- **Done when:** the project opens on the Mac and shows a blank 1920×1080 screen, fullscreen-capable.

### G1: Art templates + first sketch import — ✅ Complete
- Generate the templates (Section 1) and the `build_animations.gd` tool.
- Draw **one** rough character (body + idle) and **one** hat, and import them as `character.tscn`, tinted in 4 colors with the hat on top.
- **Done when:** your sketch is on screen in 4 colors wearing the hat, and **re-exporting it under the same name updates the game**. This proves the art workflow on day 1.

### G2: Input layer (`ButtonHub` + host actions) — ✅ Complete
- Keyboard player keys (3c), UDP source (controller-plan M7), host actions + locked-down `ui_*` actions (3b), per-source held state, generated notes in `sfx.gd` with the scale presets.
- **Button tester** scene: 32 tiles + a host panel showing arrows/Enter/Backspace and the gamepad lighting up separately. Each tile plays its note when pressed.
- **Done when:** player keys light only tiles, host keys light only the host panel, the Bluetooth gamepad drives the host panel, and `bridge.py --fake 8` lights tiles at the same time. An automated check confirms the pitch math (A4 = 440 Hz, C4 ≈ 261.6 Hz, and correct notes for every scale preset).

### G3: Players, identity, bots — ✅ Complete
- `Players` with join-on-press only, random colors and pod hats following the rules in 3e, note positions for both `note_mode` settings, full-pod tracking, bot mode, debug overlay (F3).
- **Done when:** with 32 bots, no two pod-mates ever share a color and no two pods share a hat, across 100 random rolls (a small automated check), and slots that never press are never added. Toggling F5 switches between `PER_PLAYER` and `PER_POD`, and the overlay shows the expected note names for each.

### G4: Join screen — ✅ Complete
- Joining by button press, the pod-grouped layout, the full-pod indicator, the host cursor, pick-up-and-drop for colors and hats in all four directions, swaps, and Start party (3f).
- **Done when:** using only the keyboard (and then only the gamepad), you can join 8 players across 3 pods (one full, two partial), see which pods are full, recolor a player, swap two pod-mates' colors, swap two pods' hats, and start the party.

### G5: Flow: menu → shell → results → scoreboard — ✅ Complete
- Main menu (host only), mini-game picker from the registry (greying out games that need more full pods), `minigame_shell` (title, ready check, countdown, results), running scoreboard with the 4e formula, pause menu on `host_back`, save/continue to `user://`.
- **Done when:** with a dummy "press to win" game, a full loop works: join → menu → game → results → scoreboard → menu, twice in a row. Automated checks confirm the points table in 4e, including ties and teams. Force-quitting and choosing Continue restores players, hats, colors and scores.

### G6: Split-screen framework — ✅ Complete
- `SplitScreen` with the `ROWS` and `GRID` strategies and a dummy lane (a bouncing character).
- **Done when:** both strategies lay out correctly at 1, 2, 4, 8, 9, 16, 20 and 32 players, each cell framed with the right color, hat and number. Lanes look sharp in a 4K screenshot (2a), and 32 cells run smoothly on the Mac **and on the party PC at 4K**.

### G7: Runner Rows (Story #1 — Training Montage) — ✅ Complete
- Section 6a, with unmistakable placeholder PNGs in `game/art/`, plus the shared runner pieces (`runner_body`, `course`, `runner_bot`). Covers Story #1 (Training Montage); final wuxia bushes/trees & parallax art swap happens in G16.
- **Done when:** 32 bots + 4 keyboard players play a full round; placements and scoreboard points are correct; it runs smoothly in an exported Windows build on the party PC.

### G8: Rhythm games — Cutting Logs (Story #2) & Cultivating Qi (Story #4) + Ready-Check Layout Match & SVG Splitter — ✅ Complete
- **Quick cross-cutting upgrades first:**
  - Built `game/tools/split_svg_layers.py` so a single multi-layer SVG exported from Affinity by Canva can be programmatically split into standardized, Godot-ready per-frame SVGs (`width`/`height`/`viewBox="0 0 W H"`, `_` guides skipped, `+` shared base merged, single & multi-artboard support).
  - Upgraded `MinigameShell` Ready Check (Section 4c) so split-screen and shared-stage games (Runner Rows, Cutting Logs, Cultivating Qi, etc.) show each player's Ready Check **inside their exact gameplay cell / row / pod-lane / mat**—where you confirm ready is where you play.
  - Added pod-sub-window support to `SplitScreen` (one sub-window per pod, centered leftover art cell, top-left centered pod hat badge).
- **Rhythm games (all core Artistic Director rules locked in):**
  - Built `minigames/rhythm/shared/` (`RhythmTrack` BPM/music-adaptable metadata, audio-synced `RhythmClock` with 4/4 metronome, 4/4 measure-aligned `RhythmChart` with 8-beat wait, `RhythmJudge`, `RhythmBot`).
  - Built **Cutting Logs** (Story #2) + `CuttingLogsDemo`: one sub-window per pod sharing the same random seed; untinted horizontal player lanes, NPC thrower on the right launching player-colored logs and distinct bombs along curved arcs (`ALL`, `1 2 3 4`, `4 3 2 1`, `1 1 3 3`, `3 3 1 1`, `1 3 1 3`, `3 1 3 1`), bomb −1 pt, individual scoring.
  - Built **Cultivating Qi** (Story #4) + `CultivatingQiDemo` + `template_character_sit_512.svg`: calm 30-second downbeat breathing break on one giant shared screen overlooking a central stage, small dantian target aligned to sitting template, early 4-beat converging circles, Qi swirls, grimace overlay, and floating `"PERFECT"`/`"GOOD"`/`"BAD"`/`"MISS"` labels.
  - Generated unmistakable placeholder PNGs in `game/art/` and documented them in `minigames/rhythm/ART.md`.
- **Done when:** `split_svg_layers.py` splits a multi-layer Affinity SVG cleanly; Runner Rows, Cutting Logs, and Cultivating Qi all show layout-matched Ready Checks and live title demos; both rhythm games play cleanly from start to scoreboard with keyboard + bots at 4, 16, and 32 players, with accurate beat grading and zero untextured placeholder rectangles.

---

### G9: Reaction — Blocking Arrows (Story #3) — ✅ Complete
- Confirmed Artistic Director calls: `SplitScreen` `ROWS` lane layout matching Runner Rows, **5 cycles**, **1–5 s** draw-hold wait, **450 ms** tunable hit window, per-lane `"GO"` cue, ignore presses during idle / penalize early presses during bow draw (`"Early!"`), `"Hit! XXX ms"` / `"Miss · XXX ms"` (≤ 2 s) / `"Miss"` (> 2 s), persistent wall-embedded missed arrows, ranked by most hits with fastest average reaction time tie-breaker.
- Built `minigames/reaction/blocking_arrows/` (`ReactionRules`, `ReactionBot`, `BlockingArrowsLane`, `BlockingArrows`, `BlockingArrowsDemo`, `info.tres`), wired into `MinigameRegistry` and `MinigameShell` (layout-matched Ready Check + live looping title demo).
- Generated 11 unmistakable placeholder PNGs in `game/art/` via `game/tools/generate_reaction_placeholders.py` and documented them in `minigames/reaction/ART.md`.
- **Done when:** 1–32 players (keyboard + bots) complete a full 5-cycle set, false starts during bow draw are caught cleanly, missed arrows stay embedded in the wall across cycles, and tie-breaking/scoreboard points work.

### G10: Flappy Sword Flying (Story #5) — ✅ Complete
- Confirmed Artistic Director calls: dedicated **top scenery strip** (~15.5% height) where the giant monster peeks out, roars, and stays onscreen through Act 2; **2 bordered flight tiers** for 2–8 pods (**1 single tier** when only 1 pod joins) with identical synced wall generation; pod-grouped X columns randomized within each half; **course-distance scoring** (`scroll_x + player_x`, finishers tie for 1st, `stage_cleared` flag for Story Mode gating); jetpack hold-to-rise elimination physics; finish line at the **cache of slightly transparent Chinese lion dance vehicles**.
- Built `minigames/flappy_sword/` (`FlappyRules`, `FlappyBot`, `FlappySwordStage`, `FlappySword`, `FlappySwordDemo`, `flappy_sword.tscn`, `info.tres`), wired into `MinigameRegistry` and `MinigameShell` (layout-matched Ready Check + live looping title demo + Results summary banner), added `stage_cleared` / `finisher_count` to `MinigameResults`, and added `Sfx.play_monster_roar()`.
- Generated 12 unmistakable placeholder PNGs in `game/art/` via `game/tools/generate_flappy_sword_placeholders.py` (including the translucent Chinese lion dance vehicle cache) and documented them in `minigames/flappy_sword/ART.md`.
- **Done when:** a full round transitions cleanly from normal walls → monster peeking from top scenery & roar → onscreen monster chasing with purple Qi walls → lion-dance vehicle cache finish, ranks fairly by course distance, reports whether at least one player reached the end, and stays clearly readable at 8, 20, and 32 players.

### G11: 4-Player Pod Platformer Rig + Lion Target Arena (Story #6) — ✅ Complete
- Confirmed Artistic Director calls: strictly full pods only (`needs_full_pods = true`, partial pods sit out); shared fixed platform arena where all pods compete to break scattered targets (`n / 2` targets active at once); **3 floating swords** circling horizontally/slightly tilted around the lion's head with tips matching auto-face direction; holding Shoot stops circling, sweeps the aiming ray up & down, tilts ready swords along the ray, and highlights the next sword to fire; releasing plays the sword shooting-forward animation and triggers a **5-second Qi-forming recharge animation** per sword (0 swords cannot attack); targets play forming/idle/break animations and respawn some distance away high enough to shoot over grounded stunned pods; hitting another pod stuns it for **2 seconds** (enabling tactical jump-blocking).
- Built reusable `minigames/pod_platformer/shared/` (`PodPlatformerRules`, `PodRig`, `PodPlatformerBot`) and Stage 6 `minigames/pod_platformer/target_arena/` (`PodTargetArenaStage`, `PodTargetArena`, `PodTargetArenaDemo`, `pod_target_arena.tscn`, `info.tres`), wired into `MinigameRegistry` and `MinigameShell` (layout-matched 4-seat Ready Check + live looping title demo).
- Generated 21 unmistakable placeholder PNGs in `game/art/` via `game/tools/generate_pod_platformer_placeholders.py` (including translucent normal & stunned Chinese lion dance overlays, sword shooting/Qi frames, and target forming/break frames) and documented them in `game/minigames/pod_platformer/ART.md`.
- **Done when:** 2–8 full pods (keyboard + bots) move, jump across platforms, sweep-aim, fire/recharge floating swords, jump-block/stun rivals, break targets, and finish a match with correct pod team placements and scoreboard points.

### Upcoming milestones (starting with G14 — Host as a player + Story Mode playlist!)

### G12: Arena Fighter — Platform Waves (Story #7) & Boss Fight (Story #8) — ✅ Complete
- **Stage 7 — Pill-Refining Platform Waves — ✅ Complete:**
  - Confirmed Artistic Director design: instructor in the middle refining a purifying pill with 12 surrounding herbs arcing into the cauldron across the 120s countdown; 12 side spawn points (6 left + 6 right) with 1s portal telegraph → monster wink-in; pre-set waypoint paths for slow jumping ground monsters and rarer fast flying monsters; escalating waves for 2–8 full pods; after 120s spawning stops and killing the final monster freezes pods and plays the Purifying Pill completion animation; pods ranked by most monster kills with full-pod lion podiums.
  - Built `minigames/pod_platformer/arena_waves/` (`ArenaWavesRules`, `ArenaWavesStage`, `ArenaWaves`, `ArenaWavesDemo`, `arena_waves.tscn`, `info.tres`), wired into `MinigameRegistry` and `MinigameShell`, generated 20 placeholder PNGs via `generate_arena_waves_placeholders.py`, and documented them in `minigames/pod_platformer/ART.md`.
- **Stage 8 — Giant Monster Boss Fight — ✅ Complete:**
  - Confirmed Artistic Director design: 3×3 grid platform arena (`[64..1856] × [436..1016]`, 3 bottom-tier + 2 staggered top-tier platforms) with friendly pass-through pods; 3 escalating boss attacks (2s telegraphed Row & Column Qi waves escalating to Cross & Double Row waves, plus fixed `# pods / 2` homing minions); 3 hearts per pod → translucent grounded lion + hovering ghost characters emitting scale notes & music-note-only dialogue bubbles (all pods dead → 0-pt Defeat & restart); rare Golden Revival Lotus every 30s for 5s in Phases 2 & 3; escalating moving Qi Nodes (drifting → 2-hit armored → 2-hit healing armored) triggering the Rule-of-Three Purifying Pill Clash where players mash music notes into the pill (80% fail → roar, 95% fail → roar, 100% purify into a peaceful giant player character with no final flashing banner); co-op victory with pod MVP ranking.
  - Extended shared `PodRig` / `PodPlatformerRules` with optional play bounds, pod hearts/invulnerability, Ghost mode + music-note-only dialogue bubbles, and revival; built `minigames/pod_platformer/arena_boss/` (`ArenaBossRules`, `ArenaBossStage`, `ArenaBoss`, `ArenaBossDemo`, `arena_boss.tscn`, `info.tres`), wired into `MinigameRegistry` and `MinigameShell`, generated 18 placeholder PNGs via `generate_arena_boss_placeholders.py`, and documented them in `minigames/pod_platformer/ART.md`.

### G13: Post-Celebration Basketball (Story #9) — ✅ Complete
- Confirmed Artistic Director design: **solid pod-to-pod collision physics** (`PodPlatformerRules.resolve_pod_collisions()` — pods cannot walk past each other and must jump over opponents, with smooth head-bounce vaulting); **two modes** (**1v1** for 2–8 full pods and **2v2** for 4–8 full pods); **Full Round Robin** with all matches happening simultaneously in crisp 16:9 split-screen (1–4 courts) + in-place Ready Check confirmation before every round, followed by a **Seeded Knockout Tournament** (Quarterfinals → Semifinals → full-screen Championship Final); **2-minute (120s) matches** with automatic **sudden-death overtime** on ties; **flat court with 2 side hoops** and centered tip-offs with varied vertical toss height; **true power-charge shooting** (short launch arrow + power meter, no full arc, slow feet as soon as you start to shoot, quick-tap Pump Fake); defending **Steal Lunge with 1s whiff recovery** (only from in front or directly on top — never from behind) and **jump body-blocks**; and a **point-to-point grounded 2D 3PT Hot Zone** (stays put during each point, relocates after each basket, extends up through jump height, awards +3 including off rim/backboard rebounds when ≥ 60% of the shooter's 2D body area overlaps it).
- Extended `PodPlatformerRules` & `PodRig` (`RigMode.BASKETBALL` + `resolve_pod_collisions()`), built `minigames/pod_platformer/basketball/` (`BasketballRules`, `BasketballCourt`, `BasketballBot`, `Basketball`, `BasketballDemo`, `basketball.tscn`, `info_1v1.tres`, `info_2v2.tres`), wired both modes into `MinigameRegistry` and `MinigameShell`, generated 9 placeholder PNGs via `generate_basketball_placeholders.py`, documented them in `minigames/pod_platformer/ART.md`, and added `test_g13_basketball_checks.py` + `test_basketball_g13.gd`.
- **Done when:** pods collide solidly and jump over rivals, aim with a live parabolic arc, steal/block shots, and play through simultaneous Round Robin into Knockout Finals in both 1v1 and 2v2 to the scoreboard.

### G14: Host as a player + Story Mode playlist
- Wire the host virtual slot (`HOST_SLOT = 32`, button = `host_confirm`) into eligible individual games and the scoreboard.
- Build the **Wuxia Story Mode** `Playlist` (`story/wuxia_story.tres`) chaining Stages 1–9 in order, supporting `require_clear` retry gating on Stage 5 (**Flappy Sword Flying** blocks forward progress until at least one player reaches the end), plus lightweight placeholder cutscene/title-interstitial scenes between stages (with placeholder art in `game/art/story/` and draft placeholder text).
- **Done when:** the host can play eligible games and appear on the scoreboard, Stage 5 retries in Story Mode if everyone wipes before the finish and advances once at least one player finishes, and a complete Stage 1 → Stage 9 Story Mode run plays end-to-end (including crash/resume via Continue).

### G15: Full-game playtest, tuning & party-PC soak
- Playtest all 9 story games + Free Play menu + Story Mode end-to-end with friends, bots, and real pods on the party PC at 4K.
- Apply Artistic Director gameplay/balance/feel tweaks and freeze mechanics before the final polish pass.
- *(Optional, only if ahead of schedule: Hurdle Race extra runner variant.)*
- **Done when:** every mini-game feels fun, readable from the couch, and stable at 32 players on the exported Windows build.

### G16 (FINAL BIG MILESTONE): Final Art, Mini-game Descriptions & Music
One consolidated creative-polish milestone at the very end once all gameplay is locked:
1. **Final Art Pass (Affinity by Canva → `split_svg_layers.py` → `game/art/`):** walk every `ART.md` checklist and replace every `"PLACEHOLDER"` file in `game/art/` (Runner bushes/trees & wuxia parallax layers: mountains, forests, floating islands, clouds; logs/bombs/swords; Qi/dance effects; instructor & arrows; flying swords, giant monster & purple Qi walls; pod rigs, enemies, boss states; basketball/hoops/court; title cards, menu icons, join/scoreboard UI, story cutscene art). Zero `"PLACEHOLDER"` textures remain.
2. **Final Mini-game Descriptions & Story Text:** finalize every `info.tres` (`title`, `tagline`, `how_to_play`) across all mini-games, plus all Story Mode cutscene/dialogue lines and celebratory ending text.
3. **Music & Real Audio:** add background music tracks (menu, training, rhythm songs, flying-sword + boss-roar shift, arena battles, boss fight, celebration basketball, scoreboard) and layer/replace generated tones in `sfx.gd` with final sound effects while preserving per-player musical identity where desired.
- **Done when:** every `ART.md` shows `final`, every `info.tres` has final copy, music and SFX play cleanly on the TV, and a full party rehearsal on the party PC passes with zero placeholders left on screen.

---

## 8. Schedule (party on Saturday, January 17, 2027)
Updated as of **Dec 25** with **G0–G8 complete** (including Runner Rows, Cutting Logs, Cultivating Qi, live title demos, and `split_svg_layers.py`). All gameplay is built with clear placeholders first, leaving a dedicated window at the end for **G16 (Final Art, Descriptions & Music)** before the party.

| Dates | Game & Story Milestones | Controller |
|---|---|---|
| **Dec 9–24** *(done)* | G0–G7 ✅ (skeleton, art pipeline, input, players, join screen, flow/scoreboard, split screen, Runner Rows / Story #1) | M0–M8 |
| **Dec 25** *(done)* | G8 ✅ (SVG splitter + layout-matched Ready Check + Rhythm: Cutting Logs & Cultivating Qi + live demos) | M9 (all pods) |
| **Dec 29–Jan 1** | G9 (Reaction: Blocking Arrows), G10 (Flappy Sword Flying) | Build final pods |
| **Jan 2–6** | G11 (Pod Rig + Arena PvP), G12 (Arena Waves & Boss Fight), G13 (Basketball) | Build final pods |
| **Jan 7–9** | G14 (Host player + Story Mode playlist), G15 (Playtest, balance & **mechanics freeze**) | M10 hardening |
| **Jan 10–14** | **G16 (FINAL BIG MILESTONE):** all final Affinity art swaps, final mini-game descriptions & story copy, music & real SFX | Full 32-button test |
| **Jan 15–16** | Bug fixes only; full 4K rehearsal on the party PC | Party kit packed |
| **Jan 17** | 🎉 Party | |

> [!IMPORTANT]
> Because all placeholder art is generated cleanly into `game/art/` with exact filenames and dimensions (and `split_svg_layers.py` automates Affinity SVG frame exports), mechanics can be locked by **Jan 9**, giving you a clean, uninterrupted **Jan 10–14** window for the big **G16** art, descriptions, and music milestone without any code churn.

---

## 9. Final Polish Pass (G16 — Art, Descriptions & Music)
Instead of interrupting gameplay development with piecemeal art passes, everything lives under clear placeholders until **G16**:

1. **Master placeholder audit (`game/art/`):** verify every `ART.md` across `runner/`, `rhythm/`, `reaction/`, `flappy_sword/`, `pod_platformer/`, `story/`, and `ui/`. Because every placeholder PNG in `game/art/` is visually loud and labeled `"PLACEHOLDER"`, any missed asset jumps out immediately in playtesting.
2. **Affinity by Canva replacement order (highest impact first):**
   - **Shared UI & menus:** join screen polish, scoreboard background, hand-lettered title, menu icons & title cards.
   - **Stage 1 (Runner):** bushes, trees, parallax mountains, forests, floating islands, clouds.
   - **Stages 2–4 (Rhythm & Reaction):** logs/bombs/swords, sitting character pose + grimace + meditation mats + Qi swirls + central stage, instructor & arrows, dojo/training yard backgrounds.
   - **Stage 5 (Flappy Sword):** flying swords, normal walls, giant monster (peeking/idle/roaring), purple Qi walls & streams, tier borders, finish-line lion-dance vehicle cache.
   - **Stages 6–9 (Pod Platformer & Basketball):** 4-player Chinese lion dance rig, floating swords, enemies, boss states, basketball/hoops/court, arena backgrounds.
   - **Story Mode:** cutscene/interstitial illustrations connecting Stages 1–9.
3. **Mini-game descriptions & story script:** review and finalize every `title`, `tagline`, and `how_to_play` in `info.tres` plus all Story Mode dialogue/cutscenes.
4. **Music & real SFX:** add music tracks (including the rhythm tracks for Stages 2 & 4 and the monster-roar shift in Stage 5) and real sound effects in `sfx.gd`.

---

## 10. Verification
- **Input separation:** in the button tester, every player key lights only its tile, and arrows/Enter/Backspace never light a tile. Gamepad buttons never light a tile. Space and Escape do nothing in menus.
- **Joining & Ready Check parity:** slots that never press never appear anywhere. Full-pod games (Arena Fighter variants, Basketball) include only full pods (or configured bot fill-ins), and spectators get 0 points. During Ready Check, every player's confirmation badge appears in the exact split-screen cell/row/lane they occupy during gameplay.
- **Identity rules:** pod-mates never share a color; pods never share a hat, after random assignment and after any host edit.
- **Scoring:** automated checks for the points table, ties, teams and sit-outs.
- **Placeholder & live-demo discipline:** during G8–G15, every visual asset resolves to a clearly labeled placeholder file in `game/art/` listed in `ART.md`, and **every mini-game ships with its own live looping gameplay demo** wired into `MinigameShell` showing the real gameplay loop and button-press timing; after G16, zero `"PLACEHOLDER"` assets or draft descriptions remain anywhere in the build.
- **Hardware parity:** all mini-games play identically with keyboard, bots, `--fake 8` and real pods. Pulling power on a pod mid-game releases its buttons within 250 ms, and the game carries on.
- **Host controller:** turning the Bluetooth gamepad off mid-game pauses the game; turning it back on resumes control.
- **Scale:** each game is tested at its minimum player count, at 20, and at 32 (bots fill the gap), and pod games at 2, 5, and 8 pods.
- **Resolution:** the same layout on a 1080p screen, the Mac and the 4K TV; text and art sharp on the TV; TV in Game mode with overscan off, running at 4K 60 Hz.
- **Party build:** exported Windows build, fullscreen at 4K, on the party PC with the bridge and the paired gamepad: a full 9-stage Story Mode rehearsal (join → stages 1–9 → scoreboard each time) with no errors, then a forced quit and "Continue."

---

## 11. Open Artistic Director Decisions (resolved just-in-time before each milestone)
**All 9 story mini-games (G7–G13, including Arena Waves, Giant Monster Boss Fight, and Post-Celebration Basketball 1v1 & 2v2) are complete ✅ — G14 (Host as a player + Story Mode playlist) is up next!**
