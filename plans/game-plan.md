# Game Plan: Godot Project, Art Pipeline, Input and Mini-games

## Context
This plan covers the **game** half of the project: the Godot 4.x project under `game/`. It builds on:
- `plans/one-button-party-plan.md`: the overall project, and the `ButtonHub` / `Players` design (Section 4).
- `plans/controller-plan.md`: the pods → receiver → `bridge.py` → UDP `127.0.0.1:4242` pipeline. M7 there is where it hands off to Godot.

**Goals for this plan:**
1. A clean way for you to **draw every art asset in Procreate on the iPad**, in a **loose, sketchy style**, and get it into the game with almost no friction.
2. **Many mini-games** (you'll pick them later), reachable from a **global menu** (free play). Later, a **story mode** plays them in a fixed order. The story itself is designed later, but the code gets the hook now. **Mass Runner is the first game, in two versions.**
3. **Keyboard testing that matches the real hardware exactly**, so nothing behaves differently on party day.
4. **Split-screen layouts that scale from 1 to 32 players** (or as many as there are controller buttons). The first Mass Runner version already uses them (one row per player).
5. A **Bluetooth gamepad as the host controller**, separate from the player buttons. It drives menus and can also take part in games. On the keyboard it uses **arrow keys, Enter and Backspace only**, which no player key ever uses.
6. **No character selection:** players get a random color, players on the same pod share a hat, and the host can rearrange colors and hats on the **join screen** at the start of the party.
7. **One running scoreboard** shown after every mini-game, with Mario Kart-style points.
8. **Party day: Saturday, January 17, 2027** (probable). The schedule is in Section 8.

**Decisions so far:**

| Topic | Decision |
|---|---|
| Host controller | Bluetooth gamepad (keyboard: arrows / Enter / Backspace) |
| Art | Procreate on iPad, loose sketchy style |
| Display | TV, players sitting fairly close |
| First mini-games | Mass Runner in two versions: **Runner Rows** (one row per player) and **Hurdle Race** (one giant shared track). You'll choose the rest later |
| Identity | Random color per player, hat per pod (the whole pod changes together), host can rearrange both |
| Joining | Only players who press their button join. Games that need full pods only include pods where all 4 players joined |
| Scoring | One running scoreboard after each mini-game. Mario Kart-style: the points pool grows with the player count, and 1st gets a clear bonus over 2nd |
| Party date | January 17, 2027 (probable) |
| Audio | Generated notes: each player has a note in the game's scale (default C major), flag for per-player vs. per-pod notes; real sound and music later |

---

## 1. Art pipeline: Procreate on the iPad

### Do Procreate files need converting to sprites?
**Almost not at all.** Godot reads ordinary **PNG files** directly, and an animation in Godot is just a list of PNGs (one per frame). So:
- **No sprite sheets are needed.** Procreate exports each frame as its own PNG, and Godot uses them as-is.
- **The only conversion is "export as PNG."** The `.procreate` file stays on your iPad (and in iCloud) as the editable source. The repo only gets the exported PNGs.
- **Re-exporting a drawing under the same file name updates the game automatically.** No code or scene changes.
- G1 adds a tiny Godot editor tool (`tools/build_animations.gd`) that turns a folder of frames named like `blob_run_01.png, blob_run_02.png…` into a ready-to-use animation. Adding a frame becomes: export, drop in the folder, click "rebuild."

### Procreate settings
- **Canvas size:** draw at **about 2× the largest size the asset will appear on screen** (see the size table below). Godot scales it down cleanly. Scaling up makes it blurry.
- **Background:** hide the background layer before export, so the PNG is transparent.
- **Brush:** pick **one** inking brush (a pencil or dry-ink brush suits the sketchy look) and a fixed size per asset type. Sketchy art looks unified as long as the line weight stays consistent.
- **Sketchy style tip:** draw lines **thicker than feels natural**. Thin pencil lines disappear when Godot shrinks the art.

### The tinting trick (one character drawing → every player color)
Godot's `modulate` **multiplies** colors: white becomes the player's color, black stays black, gray becomes a darker shade.
- Draw the character with **dark outlines** and **white or light-gray fills**. In the game, each player's copy is tinted to their color automatically.
- Anything that should **not** be tinted (eyes, mouth) goes on a **separate layer, exported as its own PNG**. In the game it's a child sprite with no tint.
- **Hats are separate drawings too**, attached to a "hat point" on the character (see 3e). Each hat is drawn in its own colors and never tinted, so hats stand out from the body color.
- So a character frame is: `body` (tinted) + `face` (not tinted) + the pod's `hat` (not tinted, shared across all frames).

### Simple animation
- **2–4 frames per action at 8–12 fps** is plenty. Suggested set for the shared character:

| Animation | Frames | Notes |
|---|---|---|
| `idle` | 2 | Gentle bob or blink |
| `run` | 4 | Or 2 for a bouncy waddle |
| `jump` | 1 | |
| `fall` | 1 | |
| `win` | 2 | Arms up |
| `lose` | 1–2 | Dizzy, flattened, etc. |

- **Code adds the life:** squash and stretch on jump/land, wobble, bob, flash on hit, particles, screen shake. With that, 2 hand-drawn frames feel very alive. You draw the poses; tweens do the in-betweens.
- **"Boiling" lines (optional, very on-style):** sketchy games often draw the idle pose 2–3 times nearly identically and cycle them quickly, so the lines shimmer. It costs little and makes still characters feel alive.
- **Keep the anchor fixed:** every frame uses the **same canvas size**, with the character's feet on the **same ground line** and centered horizontally. Then frames line up in Godot with no fiddling.
- **Hat point:** in every frame, the top of the head should sit near the same spot (the template marks it). Frames where the head moves a lot (e.g. squashing on landing) can be fixed in Godot by nudging the hat per frame.
- **Procreate workflow:** one Procreate file per character. Turn on **Animation Assist**; each layer (or layer group) is one frame, and onion skinning shows the previous frame. Export with **Share → Share Layers → PNG Files**. Every frame comes out as a full-canvas PNG, which keeps the anchor consistent.

### Getting files from the iPad to the repo
1. Export PNGs from Procreate and **AirDrop** them to the Mac (or save them to an iCloud Drive folder).
2. Rename them using the naming rule below, and move them into the right folder under `game/art/` or `game/minigames/<id>/art/`.
3. Switch back to Godot. It re-imports automatically.

Later, an optional helper script (`tools/import_art.py`) can watch an `art/_inbox/` folder, rename files by pattern, and move them into place. Only build it if the manual step gets tedious.

### Naming and folders
```
game/art/characters/blob/blob_run_01.png        # <character>_<animation>_<frame>.png
game/art/characters/blob/blob_run_01_face.png
game/art/hats/hat_tophat.png                    # one PNG per hat (8 hats for 8 pods, + spares)
game/art/ui/cursor.png
game/minigames/runner/art/runner_bg_far.png     # art used by only one game lives with that game
```
- Lowercase, underscores, two-digit frame numbers.
- **Source files (`.procreate`) stay out of git.** Keep them in iCloud, which is your backup. Only exported PNGs go in the repo. They're small enough that Git LFS isn't needed.

### Sizes (layout units at 1920×1080; "Draw at" is sharp on the 4K TV)
The game lays things out in 1920×1080 **units**, but the party TV is 4K, so every unit is 2×2 real pixels (see 2a). Drawing at 2× the on-screen size makes art **pixel-perfect at 4K**, and it scales down cleanly on smaller screens.

| Asset | On-screen size (layout units) | Draw at |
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
- **Procreate canvas limits:** a 3840×2160 canvas limits how many layers Procreate allows (it depends on the iPad's memory). That's fine for backgrounds; split them into a few parallax layers as separate files if you hit the limit.

### Templates (built in G1)
I'll generate a **template PNG per asset type**: canvas size, ground line, center line, hat point, a "safe area" box, and a character silhouette for scale. Import it into Procreate as a locked bottom layer and hide it before exporting.

### Placeholder-first rule
Every mini-game is built first with **placeholder art**: colored shapes or your quickest rough sketch. Final art comes later, so the art never blocks a game being playable. Each mini-game folder gets an `ART.md` checklist listing every image it needs and its status (placeholder / sketch / final). With a sketchy style, "sketch" and "final" may well be the same thing.

### Fonts and sound
- **Fonts:** a bold, hand-drawn-looking font with a free license (e.g. from Google Fonts, under the OFL), or hand-letter the title cards in Procreate. That suits the sketchy style.
- **Sound for now: generated beeps.** `sfx.gd` synthesizes short tones in code (with `AudioStreamGenerator`), so no sound files are needed. **Every player has their own musical note in the current scale**, so 32 players pressing sounds like music rather than noise. See "Player notes" below. Swapping in real sounds later only changes `sfx.gd`.
- **Music:** none for now. Add it later.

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
│   └── runner/              # Mass Runner: shared/, runner_rows/, hurdle_race/ (each with info.tres), art/, ART.md
├── story/                   # (later) story playlist + cutscene/dialogue scenes
├── art/                     # shared art (characters, hats, UI, templates)
└── tools/                   # editor/dev helpers (build_animations.gd, etc.)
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
1. **Title card + how-to-play:** big text plus a looping demo (a bot playing).
2. **Ready check:** every active player taps their button and their character hops. This doubles as "does everyone know which button is theirs?" The host can force-start.
3. **Countdown:** 3-2-1-GO with beeps.
4. **The game.**
5. **Results:** podium for the top 3, everyone's placement, and the points they earned this round.
6. **Running scoreboard** (4e).
7. Hand back to `GameManager`.

### 4d. Playlists: free play now, story later
- `GameManager` always runs a **`Playlist`**: an ordered list of entries `{minigame_id, options, before_scene, after_scene}`.
- **Free play:** pick a game from the menu, which creates a 1-entry playlist, then returns to the menu.
- **Story mode (later):** a hand-made playlist where `before_scene` / `after_scene` are your story cutscenes or dialogue scenes.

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
1. One **`SubViewportContainer` → `SubViewport` → lane** per player. Each `SubViewport` gets **its own 2D world**, so each player's physics and objects are fully separate.
2. Each lane is authored at a **fixed height** in game units (e.g. 270 units for a row, 360 for a grid cell). Its `Camera2D` zooms to fit the real cell height, so lane code never cares how many players there are. In `ROWS`, wider rows simply show more of the course ahead. All rows in one layout are the same size, so it's still fair.
3. Each cell is framed in the **player's color, with their hat and number** at the left. When a player is eliminated, their cell greys out and shows their placement.
4. Leftover cells show a live leaderboard or the game's logo.

Nothing is hard-coded to 32: the layout is computed from however many players joined (including the host player, if any).

### 5b. Shared-world mode (for games where players interact)
An option for games where players need to see each other: all cells share **one** world, with one camera per player. Use it only when needed, because separate worlds are simpler.

### 5c. Things to watch
- **Readability:** people sit close to the TV, so 135-px-tall rows at 32 players are workable. Keep row visuals simple: one character, chunky obstacles, thick lines, plain background.
- **Performance:** 32 viewports of simple 2D is fine on a typical PC, but **benchmark on the party PC** (G6). If it struggles, render lanes at half resolution (the art scales down).
- **Sound:** lanes beep through the shared `sfx` player, which caps how many sounds play at once.

---

## 6. Mass Runner (first mini-game, two versions)
Both versions share the same building blocks in `minigames/runner/shared/`:
- **`runner_body.gd`:** the one-button jump. **Tap = small jump, hold = higher jump.** Holding keeps pushing upward for up to ~0.3 s, then gravity wins; releasing early cuts the jump short. This is the classic "variable jump height" that feels great with one button.
- **`course.gd`:** generates the obstacles from a **random seed**, so every player faces exactly the same course.
- **`runner_bot.gd`:** jumps when an obstacle is near, holds longer for tall ones, and makes occasional human-like mistakes.

Each version is its own entry in the menu (`runner_rows/info.tres`, `hurdle_race/info.tres`). More versions can be added the same way later.

### 6a. Runner Rows (build first)
- **Layout:** `SplitScreen` with the `ROWS` strategy (5a). **Every player has their own row**, max 8 rows per column, more columns as needed. The rows are grouped by pod, so pod-mates (same hat) are next to each other.
- **Goal:** survive the longest. Last runner standing wins; everyone else is placed in the order they were knocked out.
- **Obstacles:** low ones (tap), tall ones (hold), and gaps. Every row gets the same course at the same time. Speed and spawn rate ramp up over time. Start with 2 obstacle types and add more once it's fun.
- **Getting hit:** the runner tumbles with a squash, a beep and a particle puff; their row greys out and shows their placement.
- **Round end:** when one runner is left, or at a time limit (survivors tie for 1st).
- **Full pods:** not needed. Anyone who joined can play.

### 6b. Hurdle Race (one giant shared track)
*Confirmed: a race with stumbles, one staggered lane per pod.*
- **Layout:** one big shared screen showing a running track from the side at a slight angle. **Each pod gets its own lane**, up to 8 lanes stacked down the screen, and **each lane is shifted a bit to the right of the one above** (a staggered start, like a real running track), so all 32 runners are visible. Pod-mates run in the same lane, slightly spaced out.
- **Goal:** a race to the finish line. Placement is by finish order (or by distance covered if the time limit runs out).
- **Hurdles:** they stand across every lane at the same distance along the track. Because the lanes are staggered, the pods reach each hurdle one after another, in a ripple down the screen. Some hurdles are taller and need a hold.
- **Clipping a hurdle:** the hurdle falls over, and the runner stumbles and loses about a second. Nobody is eliminated, so everyone stays in the race until the end.
- **Camera:** follows the leading pack. Runners who fall far behind are pinned to the left edge with a "−12 m" tag, so nobody disappears from view.
- **Full pods:** not needed (a lane with 2 players just has 2 runners). It could become a pod relay variant later, which would use `needs_full_pods`.

### 6c. Art list (`minigames/runner/ART.md`)
- Shared character (`idle`, `run`, `jump`, `fall`, `lose`), pod hats
- **Runner Rows:** 2 obstacle types (later 3–4), ground strip, simple row background
- **Hurdle Race:** hurdle (standing + knocked over), track lanes with lane lines, finish line, crowd or background, start line
- Title card + menu icon for each version

### 6d. Sounds
- **Jump:** the player's note. In `PER_PLAYER` mode a big wave of jumps plays a run of notes up and down the scale; in `PER_POD` mode each pod jumps in octaves.
- **Hold for a high jump:** sustains the note (`note_on` / `note_off`).
- **Hit or stumble:** low root with a downward slide.
- **Other:** countdown, "last 3 left" or "final stretch" fanfare, winner jingle, all in the game's scale. Try a different scale for each version (e.g. C major for Runner Rows, G mixolydian for Hurdle Race).

---

## 7. Milestones
Each milestone is one small change you can test before moving on, in the same style as the controller plan. Placeholder art throughout; the art pass runs in parallel (Section 9).

### G0: Godot project skeleton
- Create `game/project.godot` with the folders from Section 2, display settings, texture filter, autoload stubs, and the `.gitignore` entry for `.godot/`.
- **Done when:** the project opens on the Mac and shows a blank 1920×1080 screen, fullscreen-capable.

### G1: Art templates + first sketch import
- Generate the Procreate templates (Section 1) and the `build_animations.gd` tool.
- In Procreate, draw **one** rough character (body + 2-frame idle) and **one** hat, and import them as `character.tscn`, tinted in 4 colors with the hat on top.
- **Done when:** your sketch is on screen in 4 colors wearing the hat, and **re-exporting it from Procreate under the same name updates the game**. This proves the art workflow on day 1.

### G2: Input layer (`ButtonHub` + host actions)
- Keyboard player keys (3c), UDP source (controller-plan M7), host actions + locked-down `ui_*` actions (3b), per-source held state, generated notes in `sfx.gd` with the scale presets.
- **Button tester** scene: 32 tiles + a host panel showing arrows/Enter/Backspace and the gamepad lighting up separately. Each tile plays its note when pressed.
- **Done when:** player keys light only tiles, host keys light only the host panel, the Bluetooth gamepad drives the host panel, and `bridge.py --fake 8` lights tiles at the same time. An automated check confirms the pitch math (A4 = 440 Hz, C4 ≈ 261.6 Hz, and correct notes for every scale preset).

### G3: Players, identity, bots
- `Players` with join-on-press only, random colors and pod hats following the rules in 3e, note positions for both `note_mode` settings, full-pod tracking, bot mode, debug overlay (F3).
- **Done when:** with 32 bots, no two pod-mates ever share a color and no two pods share a hat, across 100 random rolls (a small automated check), and slots that never press are never added. Toggling F5 switches between `PER_PLAYER` and `PER_POD`, and the overlay shows the expected note names for each.

### G4: Join screen
- Joining by button press, the pod-grouped layout, the full-pod indicator, the host cursor, pick-up-and-drop for colors and hats in all four directions, swaps, and Start party (3f).
- **Done when:** using only the keyboard (and then only the gamepad), you can join 8 players across 3 pods (one full, two partial), see which pods are full, recolor a player, swap two pod-mates' colors, swap two pods' hats, and start the party.

### G5: Flow: menu → shell → results → scoreboard
- Main menu (host only), mini-game picker from the registry (greying out games that need more full pods), `minigame_shell` (title, ready check, countdown, results), running scoreboard with the 4e formula, pause menu on `host_back`, save/continue to `user://`.
- **Done when:** with a dummy "press to win" game, a full loop works: join → menu → game → results → scoreboard → menu, twice in a row. Automated checks confirm the points table in 4e, including ties and teams. Force-quitting and choosing Continue restores players, hats, colors and scores.

### G6: Split-screen framework
- `SplitScreen` with the `ROWS` and `GRID` strategies and a dummy lane (a bouncing character).
- **Done when:** both strategies lay out correctly at 1, 2, 4, 8, 9, 16, 20 and 32 players, each cell framed with the right color, hat and number. Lanes look sharp in a 4K screenshot (2a), and 32 cells run smoothly on the Mac **and on the party PC at 4K**.

### G7: Runner Rows
- Section 6a, with placeholder shapes first, plus the shared runner pieces (`runner_body`, `course`, `runner_bot`).
- **Done when:** 32 bots + 4 keyboard players play a full round; placements and scoreboard points are correct; it runs smoothly in an exported Windows build on the party PC.

### G8: Hurdle Race
- Section 6b, reusing the shared runner pieces.
- **Done when:** 5 pods and 8 pods (bots + keyboard) race to the finish with correct placements; stragglers stay visible.

### G9: Mass Runner art + juice
- Swap in your character, hats, obstacles, hurdles and backgrounds for both versions. Add squash and stretch, particles, screen shake and beeps.
- **Done when:** both versions are fun to watch on the TV from the couch.

### G10: Host as a player
- The host virtual slot (3b) in both runner versions and the scoreboard.
- **Done when:** the host can play a round with Enter / A and appears on the scoreboard.

### G11+: Your mini-games, one per milestone
- Each new game: `info.tres`, scene, bot, `ART.md`. No framework changes expected.

### Later: story mode, real sound, music
- The story playlist, cutscene/dialogue scenes, intro/ending. Plugs into the playlist system with no rework.
- Replace or layer the generated notes in `sfx.gd` with real sounds (e.g. a sampled instrument, still playing each player's note); add music in the game's key.

---

## 8. Schedule (party on Saturday, January 17, 2027)
About 5½ weeks from today (Wednesday, December 9). The controller milestones from `controller-plan.md` run alongside.

| Week | Game | Art | Controller |
|---|---|---|---|
| **1:** Dec 9–15 | G0–G3 | Get Procreate; style test (G1) | M0–M4 |
| **2:** Dec 16–22 | G4 join screen, G5 flow + scoreboard | Character set + hats | M5–M8 (go/no-go spike) |
| **3:** Dec 23–29 (holidays, lighter) | G6 split screen, G7 Runner Rows | Runner Rows art | M9 (all pods) |
| **4:** Dec 30–Jan 5 | G8 Hurdle Race, G9 juice, G10 host player | Hurdle Race art, join screen + UI | Build final pods |
| **5:** Jan 6–11 | G11+: your other mini-games; story mode basics | Art for new games | M10 hardening |
| Jan 12–14 | Playtest with friends; **feature freeze Wed Jan 14** | Last art swaps | Full 32-button test |
| Jan 15–16 | Bug fixes only; full rehearsal on the party PC | — | Party kit packed |
| **Jan 17** | 🎉 Party | | |

> [!IMPORTANT]
> Your other mini-games get roughly one week. Once the framework is done, a simple game takes about 1–2 days. **Decide the mini-game list by about Dec 28**, so their art can be drawn during week 4.

---

## 9. Art pass (runs in parallel with G2 onward)
1. **Style test (with G1):** one character, one hat, one background, in your sketchy style. **Check them on the actual TV** from where people will sit before drawing anything else.
2. **Shared character:** the full animation set from Section 1.
3. **Hats:** 8 + a few spares. Make them very different in **shape**, not just color, so they read even when small.
4. **Join screen + UI:** cursor, color swatches, pod frames, full-pod check mark, scoreboard background, a hand-lettered title.
5. **Mass Runner:** the list in 6c.
6. **Each later mini-game:** its own `ART.md`.

---

## 10. Verification
- **Input separation:** in the button tester, every player key lights only its tile, and arrows/Enter/Backspace never light a tile. Gamepad buttons never light a tile. Space and Escape do nothing in menus.
- **Joining:** slots that never press never appear anywhere. Full-pod games include only full pods, and partial pods show as spectators.
- **Identity rules:** pod-mates never share a color; pods never share a hat, after random assignment and after any host edit.
- **Scoring:** automated checks for the points table, ties, teams and sit-outs.
- **Hardware parity:** both runner versions play identically with keyboard, bots, `--fake 8` and real pods. Pulling power on a pod mid-game releases its buttons within 250 ms, and the game carries on.
- **Host controller:** turning the Bluetooth gamepad off mid-game pauses the game; turning it back on resumes control.
- **Scale:** each game is tested at its minimum player count, at 20, and at 32 (bots fill the gap).
- **Resolution:** the same layout on a 1080p screen, the Mac and the 4K TV; text and art sharp on the TV; TV in Game mode with overscan off, running at 4K 60 Hz.
- **Party build:** exported Windows build, fullscreen at 4K, on the party PC with the bridge and the paired gamepad: a 30-minute session (join → several rounds → scoreboard each time) with no errors, then a forced quit and "Continue."

---

## 11. Open questions
None right now. The next decisions are the remaining mini-games (by about Dec 28) and the storyline.
