# One-Button Party Games: Project Plan

## Context
This is for a birthday party less than a month away (planned 2026-12-06). It needs a set of mini-games for **21–32 players**, each holding one button they can press or hold. There are two halves:
- **Hardware:** a hub of 32 buttons on long cables, wired to microcontroller boards that show up on the PC as gamepads.
- **Software:** a Godot 4.x game for Windows. It turns each button into "player N" and runs a menu, a join screen, mini-games and a scoreboard. A normal Xbox controller is the host's menu controller.

You're new to both Godot and electronics, and you'll draw all the art yourself (AI helps only with effects and "juice"). The repo is empty except for `plans/`. Once this plan is approved, the first step is to copy it to `/home/sloh/projects/one-button-games/plans/one-button-party-plan.md`.

---

## 1. Feasibility verdict
**It's feasible, but the schedule is tight. The hardware is the bigger risk, because of shipping times and your first build. The rhythm game is the biggest software risk.**

| Piece | Difficulty for a beginner | Verdict |
|---|---|---|
| 32-button hub on 2 boards (pre-made firmware, screw terminals) | Low–medium | ✅ Do it. Soldering is optional, not on the critical path |
| Godot input layer + join screen + game flow | Medium | ✅ Core work, build it first |
| Endless runner (tap = jump, hold = higher jump) | Low | ✅ First game |
| 2–3 "micro games" (reaction, hold-timing, team mash) | Very low | ✅ Safety net: about 1 day each |
| Rhythm game (tap/hold on the beat) | Medium–high (audio sync) | ⚠️ Second priority. Keep it to one song, one track |
| Co-op platformer, teams of 4 (L/R/jump/shoot) | High | ⚠️ Stretch goal. Make it a single-screen arena, with no scrolling levels |

A realistic party set is runner + rhythm + 2–3 micro games. Add the co-op game only if week 3 goes well.

## 2. Your question: is the "two fake gamepads" mapping viable?
**Yes. Keep the two-gamepad hardware idea, but separate it out in software.**

- **No fake or virtual gamepads.** Don't use ViGEm-style virtual drivers (ViGEmBus is retired). Each **Raspberry Pi Pico running GP2040-CE firmware *is* a real USB Xbox (XInput) controller**. It has exactly the 16 inputs you listed: A B X Y, LB RB, LT RT, L3 R3, Start, Back, and the 4 D-pad directions. Two Picos give 32 buttons, with no code to write.
- **Windows limit:** XInput allows only 4 Xbox-style controllers. 2 hub boards + 1 host Xbox pad = 3, so this fits. Don't add a 4th Xbox-style device.
- **Games must never mention "A" or "LB".** One Godot autoload (`ButtonHub`) translates `(device, control)` into a **slot from 0 to 31**. A join screen then assigns each slot to a **player** (number + color). Games only ask "is player 7 held?" That gives you:
  - Two identical boards that swap device order on reboot don't matter.
  - A dead button only means a player re-joins on a spare button.
  - **Keyboard mode and a bot simulator** let you build and test every game before the hardware arrives.
  - If the hardware plan changes (another encoder, a keyboard-style board), you only update one file.
- **GP2040-CE settings that matter:**
  - **SOCD cleaning = Off.** Otherwise two players pressing Left + Right at once cancel each other out.
  - **D-pad mode = D-pad**, not stick emulation.
  - **Debounce ≈ 5–10 ms.**
  - **Leave the Guide button unwired.** It opens Windows Game Bar.
- **Godot details:**
  - LT/RT arrive as **analog axes** (`JOY_AXIS_TRIGGER_LEFT/RIGHT`). `ButtonHub` turns them into presses with a threshold (press above 0.6, release below 0.4).
  - **Close Steam** at the party. Steam Input can grab Xbox controllers.
  - Identify the host pad at boot with a "Host: press A on your controller" screen, because all three devices report as Xbox controllers.

## 2b. Alternatives: ESP8266 boards and keyboard-based input

### Can an ESP8266MOD replace the Pico H?
**Not as a drop-in replacement. Don't use it for this.**
- **No native USB.** The ESP8266 talks to the PC through a USB-to-serial chip, so it **can't appear as a gamepad or keyboard**. GP2040-CE doesn't run on it either.
- **Too few safe pins.** It has about 9 usable inputs once you avoid the boot-strap pins (GPIO0/2/15), the serial pins (1/3) and GPIO16, which has no pull-up. A Pico has 26.
- **The only way to make it work** is custom firmware that sends presses over Wi-Fi (UDP) or serial, plus a Godot-side receiver (a UDP listener, or a serial GDExtension). That's more code, more latency risk and more party-day failure modes. It's bad for a beginner on a one-month deadline.
- **If you want an ESP-family board anyway**, pick one with native USB: **ESP32-S2 or ESP32-S3**. They can act as a USB keyboard through Arduino `USBHIDKeyboard` or CircuitPython. The Pico is still the easiest, cheapest and best documented.

### Using keyboards instead of gamepads
**This works, and it's a solid option, as long as every button sends a different key.**
- **Godot (on Windows) doesn't know which keyboard a key came from.** All USB keyboards merge into one logical keyboard. So "4 keyboards × 4 inputs = 16 players" works because each of the 16 buttons sends its own key, not because Godot tells the keyboards apart. Two buttons that send the same key are the same player.
- **The rollover limit:** a standard USB keyboard reports only about **6 keys held at once**. A hacked cheap keyboard also suffers matrix **ghosting**, where phantom keys appear when 3 or more are held. **Splitting into 4 devices with 4 keys each keeps every device under the 6-key limit.** That makes your 4×4 idea a good one.
- **Ways to build "keyboards" (best first):**
  1. **Pico in keyboard mode.** GP2040-CE has a Keyboard input mode with per-pin key mapping, or you can use CircuitPython/KMK. Use **4 Picos with 4 buttons each**, or 2 Picos with 8 buttons each running NKRO firmware. Same wiring as Section 3, no soldering required.
  2. **Cheap programmable USB macro pads** (3–4 key pads, about $8–15 each). Remap each to unique keys with the vendor tool. To give players long-cable arcade buttons, **solder each external button in parallel across a key switch's two pads.** That's good soldering practice. Check that the pad's remap tool supports F13–F24 or letters before buying 4.
  3. **Gutting a regular USB keyboard.** Not recommended: you'd have to trace the key matrix, and ghosting makes simultaneous presses unreliable.
- **Key choice:** map buttons to **F13–F24** (plus a few letters if you need more than 12). Nothing in Windows or browsers uses F13–F24, so typing and shortcuts can't collide. Godot supports them as `KEY_F13`…`KEY_F24`. Never map Win, Alt, Esc or F1–F12.
- **Godot side:**
  - Ignore auto-repeat with `if event.is_echo(): return`.
  - The game window must have focus. Run it fullscreen and click into it once.
  - `ButtonHub` simply gains a key→slot table, which already exists for dev mode. **No other code changes**, which is the payoff of the slot/player abstraction.
- **Keyboards vs. gamepads, for your case:**

| | Gamepad (GP2040-CE XInput) | Keyboard (unique keys) |
|---|---|---|
| Max devices on Windows | 4 Xbox-style total (incl. host) | Effectively unlimited |
| Inputs per device | 16 (LT/RT are analog axes) | Any number; keep ≤6 held per device unless NKRO |
| Gotchas | SOCD off, Steam Input, Guide button | Key repeat, window focus, 6-key rollover |
| Scales to 32? | Yes, with 2 boards | Yes, with 6–8 small devices or NKRO |

### 8 macro pads × 4 keys on USB hubs: a viable 32-player controller?
**Yes, this is viable, and it's the lowest-effort way to get 32 inputs.**
- **USB capacity is not a problem.** One USB host controller supports up to 127 devices, and each hub counts as one of them. You can chain at most 5 hubs deep. 8 pads + 1–2 hubs is tiny by comparison, and keyboard traffic uses almost no bandwidth.
- **Hub choices:**
  - Use **one powered 10-port hub** (with its own power adapter), or two powered 7-port hubs, plugged directly into the PC. Avoid unpowered hubs and long daisy-chains.
  - Pads with RGB lighting draw more current, so the hub's power adapter matters.
  - Each pad shows up as 2–3 USB interfaces (keyboard + media keys + mouse). That's fine at 8 pads. If the PC is an older laptop and devices drop out, move half the pads to a second USB port, which often means a different controller.
- **No ghosting or rollover problem:**
  - Small macro pads normally wire **each key straight to its own chip pin, with no matrix**, so ghosting can't happen.
  - Each pad has only 4 keys, under the ~6-keys-held limit per USB keyboard. Every pad sends its own report, so the limits don't add up across pads.
  - **32 people can hold their keys at the same time.**
  - Verify it on day 1: plug in 2 pads, hold all 8 keys, and watch the button tester.
- **What to check before buying 8:**
  1. **Mappings saved on the pad itself** (onboard memory). They must not depend on vendor software running in the background.
  2. **The remap tool can program pads one at a time.** Identical cheap pads share a USB ID, so plug in and program **one pad at a time**, then label it.
  3. **The tool supports the keys you need:** 32 unique keys. Use F13–F24 (12) + 20 letters/digits, or letters/digits only, since the game window has focus.
  4. **Mechanical switches**, not membrane: sturdier when bashed at a party. Avoid pads with knobs, or leave the knobs unmapped.
  5. **Buy 1 pad first**, verify 1–4 above, then order 7 more plus 1–2 spares.
- **Ergonomics:** 4 people sharing one small pad is cramped. That's fine for team-of-4 games, where each team crowds its own pad, but awkward for individual games. Two fixes:
  - Solder a **long-cable arcade button in parallel across each key switch**. This is good beginner soldering: 2 joints per key, and the key itself still works.
  - Use **USB extension cables** (max ~5 m passive) so each pad can sit with its group.
- **Godot side:** the same unique-key → slot table as above. `event.is_echo()` filtering, F13–F24, and the focus caveats all apply.

**Recommendation:** all three paths work: Pico gamepads, Pico keyboards and macro pads. Because games only see player slots, you can pick based on which test passes first. **Macro pads are the fastest and least risky given your timeline and experience; Pico + arcade buttons gives the best party feel.** A good hedge is to buy 1 macro pad and the Pico parts now, and decide at the week-1 go/no-go spike. For the Pico paths specifically, either mode runs on the same hardware. You choose the mode in GP2040-CE's web configurator, so you can **switch at the go/no-go spike** if one misbehaves. Keyboard mode is the simpler fallback, because it avoids the XInput 4-controller cap and Steam entirely. If you go with keyboards, buy **4 Picos instead of 3** (4 × 4–8 buttons).

## 3. Hardware plan

### Architecture
```
[button puck]──2-wire cable (3–4 m)──┐
   ... x16 ...                        ├─> Pico #1 (GP2040-CE, XInput) ─USB─┐
[button puck]──2-wire cable──────────┘                                     ├─> USB hub/PC (Windows)
   ... x16 ... ─────────────────────────> Pico #2 (GP2040-CE, XInput) ─USB─┤
                                          Xbox controller (host/menus) ────┘
```
- Each button: one wire goes to a GPIO pin, the other to a shared GND bus. The pin uses its internal pull-up, so pressing the button pulls it to GND. No resistors are needed. If long cables cause phantom presses, add external 4.7–10 kΩ pull-ups.
- Use a **Pico H** (headers already soldered) on a **screw-terminal breakout board**. That means **no soldering is required** at the hub.
- **Where soldering comes in (the learning part, kept off the critical path):** wire-to-button tabs (64 easy joints), cable splices with heat-shrink, and optionally the headers on the spare Pico. If you run short on time, use crimp quick-disconnects instead.
- **Button "pucks":** a 30 mm or 60 mm arcade button in a cheap sturdy container (plastic box/tub), drilled with a step bit. Put a strain-relief zip-tie inside so tugging the cable doesn't pull the wires off the switch. Put a **number sticker** on each puck that matches the on-screen player color and number.
- **Hub box:** a project box with the 2 Picos, a GND bus, cable glands or zip-tie strain relief, and labels 1–32.

### Bill of materials (rough USD estimates, order this week, choose fast domestic shipping)
| Item | Qty | ~Cost |
|---|---|---|
| Raspberry Pi Pico H (pre-soldered headers) | 3 (1 spare) | $15–20 |
| Pico screw-terminal breakout board | 2 | $20–30 |
| Arcade buttons 30 mm (or 60 mm domes) with microswitches, mixed colors | 36 (4 spare) | $35–120 |
| Small containers/project boxes for pucks + step drill bit | 36 + 1 | $40–80 |
| 2-conductor wire, 20–22 AWG (speaker/bell wire) | ~120 m | $25–40 |
| Data-capable micro-USB cables (not charge-only!) + powered USB hub | 3 + 1 | $20–35 |
| Hub enclosure, zip ties, heat-shrink, labels | – | $20–30 |
| Temperature-controlled iron (e.g. Pinecil-class), rosin-core solder, flux, brass tip cleaner, helping hands, safety glasses | – | $50–90 |
| Multimeter (continuity beep is essential), wire strippers, flush cutters | – | $30–45 |
| Optional: crimp quick-disconnects (check tab size: 2.8 or 4.8 mm) + crimper | – | $15–25 |
| Optional backup: USB "zero-delay" arcade encoder kit | 1 | $15–25 |
| **Total** | | **~$250–450** |

### What to learn (hardware)
1. Soldering basics: tinning, heating the joint rather than the solder, through-hole vs. wire-to-tab, heat-shrink. Do a cheap practice kit or scrap wire first.
2. Using a multimeter for continuity, to find broken cables and shorts.
3. Pull-up inputs and why the button goes to GND (about 15 minutes of reading).
4. GP2040-CE: flash it by drag-and-drop UF2, then open its web configurator (boot holding a button, browse to 192.168.7.1) to assign pins and set the input mode.
5. Windows "Set up USB game controllers" (`joy.cpl`) for a first sanity check outside Godot.

## 4. Software plan (Godot 4.x, latest stable, GDScript)

### Project layout (to create in `/home/sloh/projects/one-button-games/game/`)
- `autoload/button_hub.gd`: the hardware abstraction.
  - Handles `InputEventJoypadButton`, `InputEventJoypadMotion` (triggers, with hysteresis) and `InputEventKey` (dev mode: 32 keys across 1–0, Q–P, A–L, Z–/).
  - Maps each input to a slot 0–31 through a small table: `{board_index, control} -> slot`.
  - Tracks the host device id and excludes it from slots.
  - Handles `Input.joy_connection_changed`, and re-runs board/host identification when a device reconnects.
  - API: signals `slot_pressed(slot)` and `slot_released(slot)`, plus `is_held(slot)` and `held_time(slot)`.
- `autoload/players.gd`: maps slot → player `{id, color, number, score}`. Emits `player_pressed(pid)` and `player_released(pid)`. Has a **bot mode** that fakes random presses and holds for N players, so you can test a 32-player game alone.
- `autoload/game_manager.gd`: the flow. Boot → host identification → join → menu (host pad) → mini-game → results → scoreboard → menu.
- `scenes/tester/button_tester.tscn`: a grid of 32 tiles that light up on press and show hold time. **Build this first.** It's also your hardware debugging tool at the party.
- `scenes/join/join_screen.tscn`: "press your button to join". Assigns the next color and number, and shows a big badge per player.
- `scenes/minigames/minigame.gd`: the base class. `setup(players)`, `start()`, `signal finished(results)`. Every game extends it.
- `scenes/minigames/<game>/…`: one folder per game.

### Art and juice approach (keeps your art workload sane at 32 players)
- Draw **one** character sprite set in grayscale and tint it per player with `modulate`, plus a number badge. One drawing serves all 32 players.
- AI-assisted juice: tweens (squash and stretch), screen shake, hit-stop, `GPUParticles2D` bursts, simple shaders (flash, outline), camera punch, and sound effects on every press.
- Design for a TV or projector seen from across a room: big shapes, high contrast, and player numbers always visible.

### Game build order
1. **Mass Runner:** all players on one track, offset in rows. Tap = jump, hold = higher jump (jump height scales with `held_time`, capped). Last runner standing wins. Teaches the scene, physics and spawning basics.
2. **Micro games** (pick 2–3, about 1 day each):
   - *Reaction:* press when the screen turns green; early presses are penalized.
   - *Stop at 10:* hold and release at exactly 10.0 s, with the timer hidden.
   - *Team Tug-of-War:* mash to pull your team's rope.
3. **Rhythm game** (original song you have rights to). Taps on beats and holds on long notes.
   - Sync to audio time, not frames: `get_playback_position() + AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()`. This follows the Godot docs page "Sync the gameplay with audio and music".
   - Add a calibration offset screen.
   - Write charts as a simple JSON beat list.
   - Score everyone in parallel and show a crowd heatmap of hits.
4. **Stretch, co-op team arena:** teams of 4 share one character (left/right/jump/shoot) on a single non-scrolling screen. Show 2–4 teams at a time, rotating through rounds, rather than 8 at once.

### What to learn (software)
1. Godot official "Your first 2D game" tutorial (Dodge the Creeps): nodes, scenes, signals, GDScript. About 1 day.
2. Autoloads (singletons), Input events and joypads, `Tween`, `AnimationPlayer`, `GPUParticles2D`, `CharacterBody2D`.
3. Audio sync for the rhythm game (the docs page above).
4. Exporting a Windows build and running it on the party PC.

## 5. Schedule (about 4 weeks; feature freeze 3 days before the party)
- **Day 0–1:** Order everything. Install Godot. Do the Dodge the Creeps tutorial.
- **Week 1:**
  - SW: project skeleton, `ButtonHub` (keyboard mode), `Players` + bots, button tester, join screen, Mass Runner prototype.
  - HW (when parts land): flash one Pico, wire 1 button with jumper wire, and see it in `joy.cpl` and the tester. **This is the go/no-go spike: confirm both Picos + host pad are seen and all 16 inputs per board reach Godot, including D-pad Left+Right held at the same time.** Do a soldering practice session.
- **Week 2:**
  - HW: build all 32+ pucks and the hub box, testing each with the multimeter and then the tester.
  - SW: game flow/menu/scoreboard, 2 micro games, Mass Runner polish.
- **Week 3:**
  - Full 32-button test at full cable length; check for phantom presses and adjust debounce/pull-ups.
  - Rhythm game.
  - Art pass.
- **Week 4:** Playtest with 4–8 friends (bots fill the rest), juice and bug fixes, export the Windows build, then freeze.

**Fallbacks if things slip:** the hub isn't done → switch the Picos to keyboard mode (Section 2b), use macro pads, or use the zero-delay encoder kit. A game isn't done → cut it; the micro games carry the party.

## 6. Verification
- **Hardware:** multimeter continuity for every puck. `joy.cpl` shows 2 Xbox controllers that respond to every input. Button tester lights all 32 tiles, including simultaneous D-pad L+R and Up+Down on the same board, and LT/RT. Hold all 32 buttons at once and every tile stays lit. Unplug and replug a board mid-session and the game recovers.
- **Software:** each mini-game playable with 32 bots and with keyboard input. Join screen handles late joins and duplicate presses. A full party loop (join → 3 games → scoreboard) runs for 30+ minutes without errors in an exported Windows build on the party PC.
- **Party kit checklist:** spare pucks and wire, multimeter, screwdriver, tape, the spare Pico pre-flashed with the same GP2040-CE config, a keyboard for fallback mode, and Steam closed.
