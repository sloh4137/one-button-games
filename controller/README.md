# Controller

Everything that gets button presses from the players' hands into Godot:

```
[4 buttons]─pod (D1 mini) ─ESP-NOW─> receiver (D1 mini) ─USB serial─> bridge.py ─UDP─> Godot
```

The full plan, wiring tutorial and milestones are in
[`plans/controller-plan.md`](../plans/controller-plan.md).

## What's here
| Folder | What it holds |
|---|---|
| `firmware/hello_board/` | M1: blink the LED and print the board's MAC address |
| `firmware/button_test/` | M2: print button presses over USB |
| `firmware/espnow_hello/` | M3: two-board radio test |
| `firmware/pod/` | M4: pod firmware (4 buttons → radio) |
| `firmware/receiver/` | M4: receiver firmware (radio → USB serial) |
| `bridge/` | M5–M6: Python program, serial → UDP to Godot |
| `boards.md` | Your boards (6 to start, up to 9): label, MAC address, role |

## Where things run
Everything here (Arduino IDE 2, `bridge.py`, `pytest`) runs natively on **both macOS and Windows**.
- **Party PC (Windows):** run Arduino IDE 2 and `bridge.py` with Windows Python. The repo lives on the Windows drive (`C:\Users\sloh\Documents\projects\one-button-games`) so these tools open it directly. Arduino IDE 2 can't reliably open sketches from `\\wsl.localhost\...` paths, and WSL can't see USB devices by default. From WSL, work in the same folder via `/mnt/c/Users/sloh/Documents/projects/one-button-games` (or the `~/projects/one-button-games` symlink).
- **Mac dev:** everything runs natively in this repo — use `python3` in a `.venv` for `bridge.py` / `pytest`, and `/dev/cu.usbserial-*` if plugging a board directly into the Mac.

## Flashing a board
**One-time setup (Windows or Mac):**
1. Install **Arduino IDE 2**.
2. *File → Preferences* (Mac: *Arduino IDE → Settings*) → **Additional boards manager URLs**, add:
   `https://arduino.esp8266.com/stable/package_esp8266com_index.json`
3. *Tools → Board → Boards Manager*, search **esp8266**, install it.

**Each board:**
1. Plug in the D1 mini with a **data** USB cable.
   - **Windows:** Device Manager → *Ports* shows **USB-SERIAL CH340 (COMx)**.
   - **Mac:** *Tools → Port* shows `/dev/cu.usbserial-*`.
   - Nothing shows up? Try another cable first (most cables are charge-only), then install the WCH CH340/CH34x driver.
2. Open the sketch, e.g. `firmware/hello_board/hello_board.ino`.
3. *Tools → Board → esp8266 →* **LOLIN(WEMOS) D1 R2 & mini**, and pick the port.
4. Click **Upload** (→ arrow). It ends with `Hard resetting via RTS pin...`.
5. *Tools → Serial Monitor*, set **115200 baud**.

**M1 check (`hello_board`):** the blue LED blinks once a second and the Serial Monitor shows
```
# hello_board ready
# MAC 48:3F:DA:12:34:56  uptime 3 s
```
Some garbage characters right after reset are normal. Put a sticker (B1–B6) on the board and
copy its MAC into [`boards.md`](boards.md). Repeat for every board; any board that won't
upload or print after trying two cables is marked `broken`.

**M2 check (`button_test`):** wire one D1 mini with 4 buttons on D1, D2, D5, D6 (each
button: one leg to the pin, the diagonal leg to G; see the plan, Section 2). Upload
`firmware/button_test/button_test.ino`. Each push prints exactly one pair:
```
D5 pressed
#   held: D5  bits=4
D5 released
#   held: (none)  bits=0
```
The blue LED lights while any button is held. Hold all 4: the last `held:` line shows
`D1 D2 D5 D6  bits=15`. Troubleshooting:
- **A button never prints:** its wire goes to the wrong row, or you used two legs that are
  always joined. Move the GND wire to the leg *diagonally* opposite the pin wire.
- **`warning: Dx reads pressed at startup`:** that pin is wired straight to GND (both
  wires on the same side of the button), or the button was held during reset.
- **Several presses print from one push:** a loose jumper. Reseat it; the 5 ms debounce
  handles normal button bounce.
- **Board won't boot or upload with buttons wired:** check nothing is on D3, D4 or D8.

**Upload fails (`Failed to connect` / `Timed out`)?** Close the Serial Monitor in any other
window, re-select the port, and try again. Still failing: try another USB port or cable.

## Running the bridge
Filled in at M5.

## Test results
Filled in at M8 (latency, packet loss, which power banks stay on).
