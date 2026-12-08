# Controller

Everything that gets button presses from the players' hands into Godot:

```
[5 buttons]─pod (D1 mini) ─ESP-NOW─> receiver (D1 mini) ─USB serial─> bridge.py ─UDP─> Godot
```

The full plan, wiring tutorial and milestones are in
[`plans/controller-plan.md`](../plans/controller-plan.md).

## What's here
| Folder | What it holds |
|---|---|
| `firmware/hello_board/` | M1: blink the LED and print the board's MAC address |
| `firmware/button_test/` | M2: print button presses over USB |
| `firmware/espnow_hello/` | M3: two-board radio test |
| `firmware/pod/` | M4: pod firmware (5 buttons → radio) |
| `firmware/receiver/` | M4: receiver firmware (radio → USB serial) |
| `bridge/` | M5–M6: Python program, serial → UDP to Godot |
| `boards.md` | Your 6 boards: label, MAC address, role |

## Where things run
The code lives in the WSL repo, but **Arduino IDE 2 and the bridge run on
Windows**, because WSL can't see USB devices by default. Open sketches from:

```
\\wsl.localhost\<your distro>\home\sloh\projects\one-button-games\controller\firmware\
```

## Flashing a board
Filled in at M1.

## Running the bridge
Filled in at M5.

## Test results
Filled in at M8 (latency, packet loss, which power banks stay on).
