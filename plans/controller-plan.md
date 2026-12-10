# Controller Plan: D1 Mini Pods, Receiver and Python Bridge

## Context
This plan covers only the **controller** half of the project: the code on the D1 mini boards and the Python program that passes button presses to Godot. It follows the hardware decision in `plans/one-button-party-plan.md` (Option A): **5 wireless pods × 4 buttons = 20 players** to start, designed to expand cleanly to **8 wireless pods × 4 buttons = 32 players** with zero code changes, using one receiver on USB and ESP-NOW radio.

Each milestone below is **one small change** (one commit) that you can test before moving on. Milestones 0–8 are the week-1 go/no-go spike from the main plan. Milestones 9–11 harden and scale it.

```
[4 buttons]─pod #1 (D1 mini) ┐
   ...                       ├─ ESP-NOW ─> receiver (D1 mini) ─USB serial─> bridge.py ─UDP─> Godot ButtonHub
[4 buttons]─pod #5 (D1 mini) ┘                                              (Mac or Win)  127.0.0.1:4242
(expandable to pod #8 = 32 players)
```

---

## 1. Repo layout

Milestone 0 creates this layout. Folders marked *(later)* appear when their milestone arrives.

```
one-button-games/
├── plans/                         # planning docs (this file, the main plan)
├── controller/
│   ├── README.md                  # how to flash boards and run the bridge
│   ├── boards.md                  # table of your boards (6 to start, up to 9): label, MAC, role, pod ID
│   ├── firmware/                  # Arduino sketches for the boards
│   │   ├── hello_board/           # M1: blink + print MAC address
│   │   ├── button_test/           # M2: print button presses over USB
│   │   ├── espnow_hello/          # M3: two-board radio test (sender + receiver)
│   │   ├── pod/                   # M4: the real pod firmware
│   │   │   ├── pod.ino
│   │   │   ├── config.h           #   POD_ID, edited before each upload
│   │   │   └── protocol.h         #   packet format + Wi-Fi channel (identical copy in receiver/)
│   │   ├── receiver/              # M4: the real receiver firmware
│   │   │   ├── receiver.ino
│   │   │   └── protocol.h
│   │   └── uno_hub/               # M11 (later): wired fallback, same serial format
│   └── bridge/                    # Python serial → UDP forwarder
│       ├── bridge.py
│       ├── udp_listen.py          # M6: stand-in for Godot, prints what arrives
│       ├── test_bridge.py         # parser tests (pytest)
│       ├── requirements.txt       # pyserial
│       └── run_bridge.bat         # M10: double-click launcher for the party PC
└── game/                          # (later) Godot project, see the main plan Section 4
```

**Why each Arduino sketch has its own folder:** the Arduino IDE requires a sketch's folder name to match its `.ino` file name. It also only compiles files inside that folder, so `protocol.h` is **copied** into both `pod/` and `receiver/`. If you change one, change the other. A test in M6 checks that the two copies match.

### Where things run (Mac dev vs. Windows party PC)
Everything in this repo — Arduino sketches, `bridge.py`, `pytest`, and Godot — is cross-platform and works natively on **both macOS and Windows**:

- **Developing on Mac, running on Windows on party day works cleanly.** Firmware flashed from either OS behaves identically; `bridge.py` finds the CH340 receiver by USB ID (`1A86:7523`) on both macOS (`/dev/cu.usbserial-*`) and Windows (`COMx`); UDP on `127.0.0.1:4242` is identical on both.
- **Split workflow works too:** you can do the controller milestones on Windows (with Arduino IDE 2 + Windows Python) and do all Godot game development on your Mac using keyboard debug mode and `bridge.py --fake 5` (or `--fake 8`), or plug the receiver into your Mac whenever you want to test real buttons there.
- **If you also use WSL on Windows:** USB devices don't show up inside WSL by default, so run Arduino IDE 2, `bridge.py` (Windows Python) and Godot on Windows, and **keep the repo on the Windows drive** (e.g. `C:\Users\<you>\Documents\projects\one-button-games`). Edit from WSL through `/mnt/c/...` (a symlink from `~/projects` is handy). Don't keep the repo inside WSL: Arduino IDE 2 can't reliably open sketches from `\\wsl.localhost\...` paths, and Windows Godot is slow and misses file changes there. On macOS there is no WSL split — everything runs natively in the same repo.
- **Keep the same Godot 4.x version** on both Mac and Windows so project files don't churn in git, and test the exported Windows build + `run_bridge.bat` on the party PC before party day (M10).

---

## 2. Mini electronics tutorial: D1 mini + buttons on a breadboard

### What you need for testing
| Item | Notes |
|---|---|
| 2–3 D1 minis | 1 receiver + 1–2 pods. The receiver needs **no** soldering. |
| 1–2 full-size (830-hole) breadboards | One per pod under test |
| Male-to-male jumper wires | A cheap assorted kit is fine |
| 8× 6 mm tactile push buttons (4 legs) | The tiny clicky ones from any starter kit (4 per pod under test) |
| Micro-USB **data** cables | Many cables are charge-only and won't work. If the board never shows up as a serial/COM port, try another cable first. (On a Mac, you'll also need a USB-C adapter/hub or USB-C-to-Micro-USB data cable.) |
| Soldering iron + solder | For the pod boards' header pins (see below) |
| Multimeter *(optional)* | Continuity beep mode helps find bad wires |

### Step 1: Solder the header pins (your first soldering)
The D1 minis come with loose pin strips. A pod board needs the **male pins pointing down** so it can plug into the breadboard.
1. Push the two 8-pin strips, long side down, into the breadboard, spaced so the D1 mini drops onto them. The breadboard holds them straight for you.
2. Set the D1 mini on top, component side up, pins poking through.
3. Heat each joint: touch the iron to **both the pin and the copper ring** for 1–2 seconds, then feed solder into the joint (not onto the iron). Remove the solder, then the iron. A good joint is a shiny little volcano. A ball sitting on top means you need more heat.
4. Solder one pin on each end first, check the board sits flat, then do the rest.
5. Let it cool, then lift the board out. Check no two neighboring pins are bridged by solder.

The receiver only needs USB, so you can leave it unsoldered.

### Step 2: Breadboard basics
```
    a b c d e   f g h i j
 1  o o o o o   o o o o o     Each numbered row of 5 holes (a–e) is ONE connection.
 2  o o o o o   o o o o o     The other half (f–j) is a separate connection.
 3  o o o o o   o o o o o     The groove down the middle separates them.
 ...
 +  the long red/blue strips down each edge are "rails": the whole strip is
 -  one connection. Use the blue (−) rail for GND.
```
Some breadboards split each rail in the middle, with a gap in the printed line. If yours does, bridge the gap with a jumper.

### Step 3: Know your D1 mini pins
Looking at the board from the top, with the USB port at the bottom:
```
             ┌───────────┐
       RST ──┤           ├── TX
        A0 ──┤           ├── RX
        D0 ──┤  D1 mini  ├── D1   ← button 1
button 3 → D5 ──┤           ├── D2   ← button 2
button 4 → D6 ──┤           ├── D3   (don't use)
 (spare) → D7 ──┤           ├── D4   (don't use, onboard LED)
        D8 ──┤           ├── G    ← GND
       3V3 ──┤           ├── 5V
             └───[USB]───┘
```
Your board's silkscreen is the authority. If the labels are in a different order, go by the printed labels.

- **Use D1, D2, D5, D6** for the 4 buttons (**D7** is left free as a spare pin).
- **Avoid D3, D4, D8:** they decide how the board starts up, so a button held at power-on can stop it booting. **Avoid D0:** it has no built-in pull-up.
- **Never connect 5V or 3V3 straight to G.** That's a short circuit. With this design you never need to use 5V or 3V3 at all.

### Step 4: Why the button goes to GND ("pull-up")
Inside the chip, each pin can be connected to 3.3 V through a weak resistor. The code turns this on with `pinMode(pin, INPUT_PULLUP)`.
- **Not pressed:** the resistor pulls the pin up to 3.3 V, so `digitalRead` returns **HIGH (1)**.
- **Pressed:** the button connects the pin straight to GND, so it reads **LOW (0)**.

So **pressed = LOW**. It feels backwards, but it means no resistors to buy, and the button wires carry no power, so a loose wire can't damage anything.

### Step 5: Wire it up
1. Plug the D1 mini into the breadboard **straddling the middle groove**, near the top. On a standard breadboard its pins land in columns **b** and **i**, leaving one free hole per pin in columns **a** and **j**. One hole is enough: each pin only needs one wire.
2. Run a jumper from the free hole beside **G** to the blue (−) rail on that side. Run another jumper across the bottom of the board to join the two (−) rails, so GND is on both sides.
3. Put the 4 buttons lower down on the board, each **straddling the middle groove**, a few rows apart.
4. **The diagonal trick:** a 4-leg button has two pairs of legs that are always joined. The legs **diagonally opposite** each other are always on different sides of the switch. So use two diagonal legs and you can't get it wrong.
5. For each button: jumper from the D1 mini pin (e.g. D1) to one leg's row, and from the **diagonal** leg's row to the (−) rail.

```
 D1 pin ──wire──> [button leg]       ┌──┐
                                     │  │  tactile button
                  [diagonal leg] ──wire──> (−) GND rail
```
6. Repeat for D2, D5, D6.

### Step 6: Check before you plug in
- No wire goes to 5V or 3V3.
- Each button has exactly one wire to a pin and one wire to GND.
- *(Optional)* Multimeter on continuity: probe a pin's hole and the GND rail. It should beep only while you hold that button.

Unplug USB whenever you move wires. Then plug in and run the `button_test` sketch (M2).

### Later: arcade buttons
Arcade buttons have a microswitch with 2–3 tabs. Use the **COM** and **NO** (normally open) tabs. They wire exactly like a tactile button: one tab to the pin, the other to GND. For a quick test before soldering, clip them on with alligator-clip jumpers.

---

## 3. Protocol (shared by all milestones from M4)

### Radio packet (pod → receiver), `protocol.h`
| Field | Type | Meaning |
|---|---|---|
| `magic` | `uint8_t` | Always `0xB7`. Ignore anything else, such as other ESP-NOW devices nearby. |
| `version` | `uint8_t` | `1`. Bump it if the format changes. |
| `pod_id` | `uint8_t` | `1–5` initially (expandable to `1–8` for 32 players; `10+` reserved for Uno fallback), from `config.h` |
| `buttons` | `uint8_t` | Bit 0 = D1, bit 1 = D2, bit 2 = D5, bit 3 = D6. **1 = pressed.** (Values `0–15`.) |
| `seq` | `uint16_t` | Counts up on every new packet (change or heartbeat), wraps at 65535. The 3 copies of a burst share one `seq`. |

- Send **immediately on any change**, repeated 3 times ~2 ms apart (burst).
- Otherwise send every **30 ms** as a heartbeat, even if nothing changed.
- **Debounce:** a button must read the same for 5 ms before its change counts.
- Send to the broadcast address `FF:FF:FF:FF:FF:FF` at first, so you don't have to type MAC addresses. M10 tests switching to unicast (direct to the receiver's MAC), which adds automatic radio retries.
- Fixed Wi-Fi channel, `WIFI_CHANNEL` in `protocol.h` (default 1). It lives in the shared file, not `config.h`, so pods and receiver can't drift apart: the M6 identical-copies test catches a mismatch.

### Serial lines (receiver → bridge), 115200 baud, one per line
| Line | Meaning |
|---|---|
| `S <pod> <seq> <buttons>` | A valid pod packet, e.g. `S 1 1042 5` (pod 1, buttons D1 and D5 held) |
| `R <uptime_ms> <packets>` | Receiver heartbeat, once per second |
| `# anything` | Log/comment, ignored by the bridge |

Text is easy to read in the Arduino Serial Monitor. The bridge **ignores any line it can't parse**: the ESP8266 prints some garbage at boot, and that's normal.

The Uno fallback hub (M11) prints the same `S` lines, with pod IDs 10+, so the bridge and Godot never need to know which hardware is in use.

### UDP messages (bridge → Godot), JSON, to `127.0.0.1:4242`
- Every new pod state: `{"t":"pod","pod":1,"seq":1042,"buttons":5}`
- Every 250 ms: `{"t":"status","receiver_ok":true,"pods":{"1":{"age_ms":12,"loss":0.004}, ...}}`

**Slot mapping (in Godot):** `slot = (pod - 1) * 4 + bit`. Pod 1 = slots 0–3, pod 5 = slots 16–19, and if expanded to 8 pods, pod 8 = slots 28–31 (32 players total, fitting teams of 4 cleanly).

**Who does what:**
- The **bridge** drops duplicate and stale packets (by `seq`), so each burst arrives in Godot once. It also measures packet loss from gaps in `seq`. If a pod goes silent for over 1 s and then sends a low `seq`, or sends 4 low `seq`s in a row (a quick reboot with no real silence), or jumps more than 500 ahead (a restart that looks "ahead" through wraparound), the bridge treats it as a reboot and accepts it. A gap after more than 1 s of silence (pod out of range, receiver unplugged) isn't counted as loss: the bridge just picks up from the new `seq`.
- **Godot's `ButtonHub`** owns the safety rule: a pod silent for **250 ms or more** has all its buttons released. Godot must do this itself, because if the bridge crashes, nothing would release the buttons.

---

## 4. Milestones

Each milestone lists **files**, **steps** and **done when**. Commit when "done when" is true.

### M0: Repo scaffolding
- **Files:** the folders from Section 1, `controller/README.md` (short: what's here, links to this plan), `controller/boards.md` (empty table), `.gitignore` (Python `__pycache__/`, `.venv/`, Godot `.godot/`, Arduino `build/`).
- **Done when:** the layout exists and is committed.

### M1: Toolchain + hello board
- **Steps (on Windows or Mac):**
  1. Install **Arduino IDE 2**.
  2. In *Preferences / Settings → Additional boards manager URLs*, add `https://arduino.esp8266.com/stable/package_esp8266com_index.json`. Then *Tools → Board → Boards Manager*, install **esp8266**.
  3. Plug in a D1 mini.
     - **Windows:** in Device Manager it should appear under *Ports* as **USB-SERIAL CH340 (COMx)**. If not: try another cable (most common), then install the CH340 driver.
     - **Mac:** it should appear under *Tools → Port* as `/dev/cu.usbserial-*` (modern macOS includes a built-in CH340 driver; if not, try another cable/adapter first, then install the WCH CH34x driver).
  4. Select board **LOLIN(WEMOS) D1 R2 & mini** and its serial/COM port.
  5. Write `hello_board.ino`: blink the onboard LED (`LED_BUILTIN`, which is on when the pin is LOW) and print `WiFi.macAddress()` to Serial every second.
  6. Upload to **all 6 boards** one at a time. Put a sticker on each (B1–B6) and record its MAC address in `boards.md`.
- **Done when:** all 6 boards blink and print their MAC; `boards.md` is filled in. Any board that fails is set aside as broken.

### M2: Buttons on the breadboard
- **Steps:** wire one D1 mini as in Section 2. Write `button_test.ino`: set D1, D2, D5, D6 to `INPUT_PULLUP`, debounce for 5 ms, print `D5 pressed` / `D5 released` on each change.
- **Done when:** every button prints press and release exactly once per push (no repeats from bounce), and holding all 4 at once shows all 4 pressed.

### M3: ESP-NOW hello (two boards, no buttons)
- **Steps:** `espnow_hello/` holds two tiny sketches (in sub-folders `sender/` and `receiver/`). The sender broadcasts a counter 10 times a second. The receiver prints each counter and the sender's MAC.
  - Key ESP8266 calls: `WiFi.mode(WIFI_STA)`, `WiFi.disconnect()`, `wifi_set_channel(1)` (needs `#include <user_interface.h>` inside `extern "C" {}`), `esp_now_init()`, `esp_now_set_self_role(...)`, `esp_now_add_peer(...)`, `esp_now_send(...)`, `esp_now_register_recv_cb(...)` from `<espnow.h>`.
  - In the receive callback, only **copy** the data into a buffer and set a flag. Print from `loop()`. Printing inside the callback can crash the board.
- **Done when:** the receiver prints counters steadily with few or no gaps, across the room.

### M4: Real pod + receiver firmware
- **Files:** `pod/pod.ino`, `pod/config.h`, `pod/protocol.h`, `receiver/receiver.ino`, `receiver/protocol.h`.
- **Pod:** reads the 4 buttons with debounce, sends packets per Section 3 (burst on change, 30 ms heartbeat, `seq`). Flashes the onboard LED briefly on button changes so you can see it working.
  - The LED is on D4, which is fine as an *output* after boot; it just must not have a button on it.
- **Receiver:** checks `magic`, `version` and the packet length, then prints `S` lines. Prints an `R` line every second.
- **Steps:** set `POD_ID 1` in `config.h`, flash the pod board. Flash the receiver. Watch the Serial Monitor on the receiver.
- **Done when:** with no buttons held you see a steady stream of `S 1 <seq> 0`. Pressing buttons changes the last number to the right bits. Unplugging the pod stops the `S` lines while `R` lines continue.

### M5: Python bridge v1, monitor mode
- **Files:** `bridge/bridge.py`, `bridge/requirements.txt`, `bridge/test_bridge.py`.
- **Behavior:**
  - Finds the receiver automatically by its CH340 USB ID (`1A86:7523`) with `serial.tools.list_ports` (works on both Windows and macOS). Also accepts `--port COM5` or `--port /dev/cu.usbserial-...` to choose by hand.
  - Parses lines into records; ignores junk.
  - `--monitor` prints a live table, refreshed 10 times a second: each pod, its 4 buttons as `■ □ ■ □`, time since the last packet, and packet loss %.
- **Tests:** `pytest` covers the line parser (good lines, junk lines, boot garbage) and `seq` wraparound. These run anywhere (Mac, Windows, or WSL) without hardware.
- **Setup:**
  - **Windows:** `py -m pip install -r requirements.txt`, then `py bridge.py --monitor`.
  - **Mac:** `python3 -m pip install -r requirements.txt` (in a `.venv`), then `python3 bridge.py --monitor`.
- **Done when:** the table shows pod 1 and updates as you press buttons; unit tests pass.

### M6: Bridge v2, UDP forwarding + fake pods
- **Behavior added to `bridge.py`:**
  - Sends the UDP JSON messages from Section 3 to `127.0.0.1:4242` (`--udp-port` to change it).
  - Drops duplicates and stale packets; detects pod reboots.
  - **Reconnects automatically** if the receiver is unplugged: it keeps retrying every second and prints a clear message.
  - `--fake N` (e.g. `--fake 5` for 20 players or `--fake 8` for 32 players) invents `N` 4-button pods that press and hold random buttons, **without any hardware**. This lets you build and stress-test the Godot side on your Mac at any time.
- **`udp_listen.py`:** a tiny stand-in for Godot. It prints each message it receives.
- **Tests:** dedupe/stale/reboot logic, and a check that `pod/protocol.h` and `receiver/protocol.h` are identical.
- **Done when:** `bridge.py` + `udp_listen.py` show live presses from the real pod, and `bridge.py --fake 5` (and `--fake 8`) produces believable traffic with no board plugged in.

### M7: Godot hand-off (UDP + keyboard debug in `ButtonHub`)
This is the meeting point with the game plan (main plan, Section 4). The controller side is finished once Godot can see the pods.
- **Files:** `game/autoload/button_hub.gd` (UDP + keyboard sources), and the button tester scene if it doesn't exist yet.
- **Behavior:**
  - Bind explicitly to localhost: `PacketPeerUDP.bind(4242, "127.0.0.1")` (avoids Windows Firewall prompts). Read all waiting packets every frame, `JSON.parse_string`, map `(pod - 1) * 4 + bit` to a slot, and release all of a pod's UDP slots after 250 ms of silence.
  - **Simultaneous keyboard debug mode:** map keyboard keys alongside UDP, using physical key codes and ignoring `event.is_echo()`. Use 4 keys per pod: `1234` / `5678` / `QWER` / `TYUI` / `ASDF` / `GHJK` / `ZXCV` / `BNM,` for slots 0–31. Arrow keys, Enter and Backspace are reserved for the host controller (see `plans/game-plan.md` Section 3). Track held state **per source** (`udp_held[slot]` and `key_held[slot]`, combined with `or`). That way you can test with real buttons, `--fake`, and keyboard keys interchangeably — and a UDP timeout on an unplugged pod never cancels a held keyboard key.
  - Emit `slot_pressed` / `slot_released` only on combined state changes.
- **Done when:** the button tester lights the right tiles for the real pod, for `--fake 5` / `--fake 8`, and for keyboard keys. Unplugging the pod releases its tiles within a quarter second without affecting keyboard input.

### M8: Go/no-go spike (2 pods)
- **Steps:**
  1. Build a second breadboard pod, flash it with `POD_ID 2`.
  2. **Hold all 8 buttons** at once: every tile stays lit, nothing sticks after release.
  3. **Latency:** film the button and the screen together with your phone's slow-motion mode (240 fps). Count frames between the finger pressing and the tile lighting; each frame is ~4 ms. Do 10 presses. Write down the average and the worst.
  4. **Soak test:** leave it running for 30 minutes with phones nearby, pressing now and then. Watch packet loss in `--monitor` or the tester.
  5. **Power bank test:** run a pod from each power bank you plan to use for 30+ minutes. Note which banks switch themselves off.
- **Record results** in `controller/README.md` (latency, loss %, which power banks work).
- **Go:** loss under ~1%, no stuck buttons, latency under ~50 ms. **No-go:** jump to M11 (Uno wired hub) and continue there; the bridge and Godot don't change.

### M9: All 5 pods (20 players) — and optional expansion to 8 pods (32 players)
- **Steps:** flash pods 3–5 (`POD_ID` 3, 4, 5), label each pod with its ID and its 4 player slots. Fill in `boards.md`. Move pods from breadboard to their final build (soldered wires or protoboard, main plan Section 2c).
- **Done when:** all 20 tiles (slots 0–19) light up, including all 20 held at once.
- **Expanding later to 8 pods (32 players):** get 3 more D1 minis (plus a spare), run M1's `hello_board` on them, add them to `boards.md`, and flash them with `POD_ID` 6, 7, and 8. The receiver, `bridge.py`, and Godot need **zero code changes** — slots 20–31 light up automatically.

### M10: Hardening for party day
- **Channel choice:** at the venue (or at home as a stand-in), use a phone Wi-Fi analyzer app to find the quietest of channels 1, 6 and 11. Change it in one line (`WIFI_CHANNEL` in `protocol.h`), copy the file to the other folder, and reflash all boards.
- **Unicast test:** put the receiver's MAC (from `boards.md`) in `config.h` and send to it directly instead of broadcasting. Compare packet loss in a 10-minute run. Keep whichever is better.
- **Pod status:** the bridge `status` message drives a green/red dot per pod in the button tester.
- **`run_bridge.bat` + Windows rehearsal:** double-click on the Windows party PC to start the bridge (stays open and shows the monitor table), and run the exported Windows Godot build alongside it to verify serial port detection, UDP loopback, host controller, audio latency, and display scaling on the actual party machine.
- **Done when:** a full bridge + exported Windows Godot session survives unplugging and replugging the receiver, and power-cycling a pod, without restarting anything.

### M11: Uno wired hub (fallback, only if needed)
- **Files:** `firmware/uno_hub/uno_hub.ino`.
- **Behavior:** reads up to 16 buttons (e.g. D2–D13, A0–A3) with `INPUT_PULLUP` and debounce. Prints `S <pod> <seq> <buttons>` lines in groups of 4 buttons, as pods 10, 11, 12, 13…, plus `R` heartbeats. The bridge also needs to recognize the Uno's USB ID (Elegoo Unos often use a CH340 too; check in Device Manager / `list_ports`).
- **Done when:** the button tester shows Uno buttons with no changes to Godot code.

---

## 5. Risks and things to watch
- **Charge-only USB cables** are the #1 "my board doesn't work" cause. Mark known-good data cables with tape.
- **Boot pins:** a button wired to D3, D4 or D8 can stop a pod booting. Stick to D1, D2, D5, D6 (D7 spare).
- **Power banks auto-off** at low current. Test them in M8, not on party day.
- **Garbage on the serial line** at boot (it's at a different baud rate). The bridge ignores it by design; don't "fix" it.
- **Rhythm game timing** depends on the M8 latency numbers. Share them with the game side before building the rhythm game.
