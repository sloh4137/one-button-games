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

**M3 check (`espnow_hello`):** two boards, no buttons needed (unplug the button jumpers or
use a bare board). Each half is its own sketch:
1. Flash `firmware/espnow_hello/receiver/receiver.ino` to one board (e.g. B1). Leave it on USB
   with the Serial Monitor open.
2. Flash `firmware/espnow_hello/sender/sender.ino` to the other (e.g. B2). Its LED flickers
   10 times a second; its Serial Monitor shows `# sent 10 ...`, `# sent 20 ...`.
3. The receiver prints one line per packet and a summary every 5 s:
```
# new sender E8:DB:84:9C:02:A8
counter 41  from E8:DB:84:9C:02:A8
counter 42  from E8:DB:84:9C:02:A8
# last 5 s: got 50, missed 0 (0.0%)   total: got 412, missed 1 (0.2%)
```
4. Unplug the sender from the PC and power it from a power bank or phone charger. Walk it
   to the far side of the room, then into the next room. Watch the `missed` numbers.

**Done when** the counters keep coming steadily across the room with few or no gaps
(about 1% or less in the total). Write the rough loss you saw in the Test results below.
Troubleshooting:
- **Receiver prints nothing:** both sketches must use the same `WIFI_CHANNEL` (1). Press
  RST on the sender, then check its Serial Monitor says `sending 10 packets a second`.
- **`# no packets for 1 s`:** the sender lost power or went out of range.
- **`ignored N` in the summary:** another ESP-NOW device nearby. Harmless; it's filtered out.
- **`counter went backwards`:** the sender restarted (reset or power blip). Normal if you
  just replugged it.

**M4 check (`pod` + `receiver`):** the real firmware. Use the M2 breadboard (4 buttons on
D1, D2, D5, D6) for the pod.
1. Open `firmware/pod/config.h`, check `POD_ID 1`. Upload `firmware/pod/pod.ino` to the
   breadboard board.
2. Upload `firmware/receiver/receiver.ino` to the other board. Keep it on USB with the Serial
   Monitor open. Its blue LED blinks briefly once a second.
3. With no buttons held you see a steady stream (about 33 a second) plus one `R` line a second:
```
# receiver ready, MAC E8:DB:84:9B:AF:72, channel 1, protocol v1
S 1 1041 0
S 1 1042 0
R 61000 2034
```
4. Press D1 and D5: the last number becomes `5` (bit 0 = D1 = 1, bit 1 = D2 = 2,
   bit 2 = D5 = 4, bit 3 = D6 = 8). Each change shows up as 3 identical lines (the burst,
   same `seq`); the bridge drops the repeats later. The pod's LED flashes on each change.
5. Unplug the pod: `S` lines stop, `R` lines continue (their packet count stops growing).
   Plug it back in: `S` lines resume with a low `seq` (the pod restarted).

The Serial Monitor scrolls fast. Untick *Autoscroll* to read it, or wait for M5's table.
Troubleshooting:
- **Only `R` lines:** pod not powered, or `protocol.h` differs between the folders (channel or
  version). The two copies must be identical.
- **`# ignored N foreign packets`:** another ESP-NOW device (or a board still running
  `espnow_hello`). Harmless.
- **`dropped N (queue full)`:** shouldn't happen at this traffic level; the receiver's `loop()` is falling behind and needs a look.

**Upload fails (`Failed to connect` / `Timed out`)?** Close the Serial Monitor in any other
window, re-select the port, and try again. Still failing: try another USB port or cable.

## Running the bridge
`bridge/bridge.py` reads the receiver over USB and passes presses to Godot as UDP JSON on
`127.0.0.1:4242`. It finds the receiver by itself (CH340 chip, USB ID `1A86:7523`), and if
the receiver is unplugged it keeps retrying every second: just plug it back in.

**One-time setup**
- **Windows:** install Python 3 from [python.org](https://www.python.org/downloads/) (keep
  *py launcher* ticked). The `python` that's already there is only a Microsoft Store shortcut.
  Then, in the `controller\bridge` folder:
  `py -m pip install -r requirements.txt`
- **Mac:** in `controller/bridge`:
  `python3 -m venv .venv && source .venv/bin/activate && pip install -r requirements.txt`

Run it on the OS the receiver is plugged into (WSL can't see USB). **Close the Arduino Serial
Monitor first**: only one program can use the port at a time.

| Command (Windows `py`, Mac `python3`) | What it shows |
|---|---|
| `py bridge.py --monitor` | Live table, refreshed 10 times a second (below) |
| `py bridge.py` | One line per button change: `pod 1: D1 D5  bits=5  seq=1042` |
| `py bridge.py --raw` | Every serial line exactly as received |
| `py bridge.py --list-ports` | All serial ports, and which one is the receiver |
| `py bridge.py --port COM5 --monitor` | Choose the port by hand (Mac: `/dev/cu.usbserial-...`) |
| `py bridge.py --fake 5 --monitor` | **No hardware:** 5 invented pods (20 players) pressing random buttons. `--fake 8` = 32 players |
| `py udp_listen.py` | A stand-in for Godot: prints what the bridge sends (run in a second terminal) |

Every mode sends UDP to Godot; `--udp-port` changes the port. Nothing listening is fine.

```
Receiver: OK   up 312 s   10291 packets   last beat  402 ms ago

Pod  Slots   D1  D2  D5  D6    Last packet   Loss 10s   Loss total   Packets
  1  0-3     ■   □   ■   □        12 ms        0.0%       0.4%        9370
```
- **Last packet:** a pod sends every 30 ms, so this stays under ~40 ms. Over 250 ms it shows
  `SILENT` (Godot will release that pod's buttons).
- **Loss:** packets that never arrived, from gaps in `seq`. Burst repeats aren't counted.
  `Loss 10s` is the last 10 seconds; `Loss total` is since the bridge started.
- `restarted Nx` after a pod: it rebooted (power blip or reset). Not counted as loss.
- `Receiver: NOT CONNECTED`: unplugged or busy port; the bridge reconnects by itself.

**What Godot receives** (one JSON object per UDP packet):
- every new pod packet, about 33 a second per pod (burst repeats already removed):
  `{"t":"pod","pod":1,"seq":1042,"buttons":5}`
- every 250 ms: `{"t":"status","receiver_ok":true,"pods":{"1":{"age_ms":12,"loss":0.004}}}`
  (`loss` is the last 10 s, 0–1)

`udp_listen.py` shows button changes as player slots (`slot = (pod - 1) * 4 + bit`), a
`[status]` line each second, and `pod N silent for 250 ms` when Godot would release a pod's
buttons. `--all` prints every message. Godot and `udp_listen.py` can't both listen on 4242:
close one first.

**Tests** (no hardware needed, run anywhere incl. WSL): `py -m pytest` / `python3 -m pytest`
in `controller/bridge`.

**M5 check:** `py bridge.py --monitor` with the receiver (B1) plugged in and pod 1 (B2) on.
Pod 1's row updates as you press buttons, `Last packet` stays small, and the tests pass.
Troubleshooting:
- **`Couldn't find the receiver`:** it lists the ports it sees. Try another cable, or pass
  `--port` by hand.
- **`Couldn't open COM5 ... access denied`:** close the Arduino Serial Monitor (or another
  bridge) that has the port open.
- **`Receiver: waiting for its first heartbeat` for more than a second or two:** press RST on
  the receiver; if it stays, reflash `receiver.ino`.
- **`lost the receiver`:** the USB cable moved. Plug it back in; the bridge reconnects.

**M6 check:** two terminals in `controller\bridge`:
1. `py udp_listen.py` in one, `py bridge.py` in the other, with B1 plugged in and pod 1 on.
   Presses show in both. The listener's `[status]` line shows `receiver_ok=True` and
   about 33 pod msgs/s.
2. Unplug the receiver: the bridge prints `lost the receiver`, the listener shows pod 1
   silent and `receiver_ok=False`. Plug it back in: `connected ... (reconnected)`, presses
   flow again without restarting anything.
3. Unplug the receiver and stop the bridge (Ctrl+C), then `py bridge.py --fake 5`, then
   `--fake 8`: the listener shows believable presses on pods 1–5 / 1–8.
4. When you stop the listener it prints `Repeats seen: 0`.

## Test results
**M3 (`espnow_hello`, broadcast, channel 1, B1 receiver / B2 sender on a power bank):**
walking around the room and into the next one, 606 packets sent, 6 missed (1.0%). Steady
5 s windows with the sender in the room showed 0 missed, so the misses came in short
bursts while moving. Passes for M3, but it's right at the M8 go limit (~1%), so watch loss
in the M8 soak test and try unicast and a quieter channel in M10.

Filled in at M8 (latency, packet loss, which power banks stay on).
