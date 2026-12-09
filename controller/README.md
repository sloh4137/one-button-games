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
- **Party PC (Windows):** run Arduino IDE 2 and `bridge.py` with Windows Python. (If you edit via WSL, open sketches from `\\wsl.localhost\<distro>\...\controller\firmware\` because WSL can't see USB devices by default.)
- **Mac dev:** everything runs natively in this repo — use `python3` in a `.venv` for `bridge.py` / `pytest`, and `/dev/cu.usbserial-*` if plugging a board directly into the Mac.

## Flashing a board
Filled in at M1.

## Running the bridge
Filled in at M5.

## Test results
Filled in at M8 (latency, packet loss, which power banks stay on).
