"""bridge.py: reads button packets from the USB receiver (see plans/controller-plan.md).

Milestone 5: find the receiver, parse its serial lines, track each pod, and
show a live table with --monitor. (M6 adds UDP forwarding to Godot, automatic
reconnect, and --fake pods.)

    py bridge.py --monitor              # Windows
    python3 bridge.py --monitor         # Mac
    py bridge.py --port COM5 --monitor  # choose the port by hand

Serial lines from the receiver (115200 baud, one per line):
    S <pod> <seq> <buttons>     a pod packet, e.g. "S 1 1042 5"
    R <uptime_ms> <packets>     receiver heartbeat, once a second
    # anything                  log line
Anything else (boot garbage, half lines) is ignored on purpose.
"""

from __future__ import annotations

import argparse
import sys
import time
from collections import deque
from dataclasses import dataclass, field

BAUD = 115200
CH340_VID = 0x1A86  # the USB-serial chip on the D1 mini
CH340_PID = 0x7523

POD_TIMEOUT_S = 0.25      # Godot releases a silent pod's buttons after this; we flag it
REBOOT_SILENCE_S = 1.0    # silent this long, then a lower seq = the pod restarted
REBOOT_STALE_RUN = 4      # this many stale packets in a row = the pod restarted
LOSS_WINDOW_S = 10.0      # "recent loss" covers this many seconds
RECEIVER_TIMEOUT_S = 2.5  # no R line for this long = receiver not OK

BUTTON_NAMES = ("D1", "D2", "D5", "D6")  # bit 0..3
NUM_BUTTONS = len(BUTTON_NAMES)


# ---------------------------------------------------------------------------
# Parsing
# ---------------------------------------------------------------------------

@dataclass(frozen=True)
class PodPacket:
    pod: int
    seq: int
    buttons: int


@dataclass(frozen=True)
class ReceiverBeat:
    uptime_ms: int
    packets: int


def parse_line(line: str | bytes) -> PodPacket | ReceiverBeat | None:
    """Turn one serial line into a record, or None if it isn't a valid S/R line."""
    if isinstance(line, bytes):
        line = line.decode("ascii", errors="replace")
    parts = line.strip().split()
    if not parts:
        return None
    try:
        if parts[0] == "S" and len(parts) == 4:
            pod, seq, buttons = (int(p) for p in parts[1:])
            if 1 <= pod <= 255 and 0 <= seq <= 0xFFFF and 0 <= buttons <= 0xF:
                return PodPacket(pod, seq, buttons)
        elif parts[0] == "R" and len(parts) == 3:
            uptime_ms, packets = (int(p) for p in parts[1:])
            if uptime_ms >= 0 and packets >= 0:
                return ReceiverBeat(uptime_ms, packets)
    except ValueError:  # "S 1 1x2 5", or a non-ASCII digit
        pass
    return None


def seq_diff(new: int, old: int) -> int:
    """How far new is ahead of old, allowing for wraparound at 65535 -> 0.

    Result is in -32768..32767: positive = newer, 0 = same, negative = older.
    """
    return ((new - old + 0x8000) & 0xFFFF) - 0x8000


# ---------------------------------------------------------------------------
# Tracking pods
# ---------------------------------------------------------------------------

NEW, DUPLICATE, STALE, REBOOT, FIRST = "new", "duplicate", "stale", "reboot", "first"


@dataclass
class PodTracker:
    """Everything the bridge knows about one pod."""

    pod: int
    seq: int = -1
    buttons: int = 0
    last_seen: float = 0.0
    received: int = 0  # distinct packets (repeats from a burst not counted)
    missed: int = 0    # seq numbers that never arrived
    reboots: int = 0
    stale_run: int = 0
    # (time, missed-before-this-packet) for each new packet, for recent loss
    _recent: deque = field(default_factory=deque, repr=False)

    def update(self, pkt: PodPacket, now: float) -> str:
        """Feed one packet. Returns what it was: first/new/duplicate/stale/reboot.

        Only first, new and reboot carry fresh state worth passing on.
        """
        silent_for = now - self.last_seen

        if self.seq < 0:
            kind, gap = FIRST, 0
        else:
            d = seq_diff(pkt.seq, self.seq)
            if d == 0:
                self.last_seen = now
                return DUPLICATE
            if d > 0:
                kind, gap = NEW, d - 1
            else:
                self.stale_run += 1
                if silent_for > REBOOT_SILENCE_S or self.stale_run >= REBOOT_STALE_RUN:
                    kind, gap = REBOOT, 0
                    self.reboots += 1
                else:
                    # Don't refresh last_seen: a pod sending only old packets
                    # isn't really alive.
                    return STALE

        self.stale_run = 0
        self.seq = pkt.seq
        self.buttons = pkt.buttons
        self.last_seen = now
        self.received += 1
        self.missed += gap
        self._recent.append((now, gap))
        self._trim(now)
        return kind

    def _trim(self, now: float) -> None:
        while self._recent and now - self._recent[0][0] > LOSS_WINDOW_S:
            self._recent.popleft()

    def recent_loss(self, now: float) -> float | None:
        """Fraction lost over the last LOSS_WINDOW_S seconds, or None if no data."""
        self._trim(now)
        got = len(self._recent)
        lost = sum(g for _, g in self._recent)
        return lost / (got + lost) if got + lost else None

    def total_loss(self) -> float | None:
        total = self.received + self.missed
        return self.missed / total if total else None

    def age(self, now: float) -> float:
        return now - self.last_seen


@dataclass
class BridgeState:
    """All pods plus the receiver's own heartbeat."""

    pods: dict[int, PodTracker] = field(default_factory=dict)
    receiver_uptime_ms: int | None = None
    receiver_packets: int | None = None
    receiver_last_beat: float | None = None
    receiver_restarts: int = 0
    lines_ignored: int = 0

    def handle_line(self, line: str | bytes, now: float):
        """Parse and apply one serial line. Returns (record, kind) or (None, None)."""
        rec = parse_line(line)
        if rec is None:
            text = line.decode("ascii", "replace") if isinstance(line, bytes) else line
            if text.strip() and not text.lstrip().startswith("#"):
                self.lines_ignored += 1
            return None, None
        if isinstance(rec, ReceiverBeat):
            if self.receiver_uptime_ms is not None and rec.uptime_ms < self.receiver_uptime_ms:
                self.receiver_restarts += 1
            self.receiver_uptime_ms = rec.uptime_ms
            self.receiver_packets = rec.packets
            self.receiver_last_beat = now
            return rec, None
        tracker = self.pods.get(rec.pod)
        if tracker is None:
            tracker = self.pods[rec.pod] = PodTracker(rec.pod)
        return rec, tracker.update(rec, now)

    def receiver_ok(self, now: float) -> bool:
        return (self.receiver_last_beat is not None
                and now - self.receiver_last_beat <= RECEIVER_TIMEOUT_S)


# ---------------------------------------------------------------------------
# Display
# ---------------------------------------------------------------------------

def button_boxes(bits: int) -> str:
    # 3 spaces so each box sits under its "D1  D2  D5  D6" header.
    return "   ".join("■" if bits & (1 << i) else "□" for i in range(NUM_BUTTONS))


def held_names(bits: int) -> str:
    names = [n for i, n in enumerate(BUTTON_NAMES) if bits & (1 << i)]
    return " ".join(names) if names else "(none)"


def fmt_pct(x: float | None) -> str:
    return "  -  " if x is None else f"{100 * x:4.1f}%"


def fmt_age(seconds: float) -> str:
    if seconds < 1:
        return f"{seconds * 1000:4.0f} ms"
    return f"{seconds:5.1f} s"


def render_table(state: BridgeState, now: float, port: str) -> str:
    lines = [f"One Button bridge, monitor   port {port}   (Ctrl+C to quit)", ""]
    if state.receiver_last_beat is None:
        lines.append("Receiver: waiting for its first heartbeat (R line)...")
    else:
        status = "OK" if state.receiver_ok(now) else "NO HEARTBEAT"
        lines.append(
            f"Receiver: {status}   up {state.receiver_uptime_ms / 1000:.0f} s   "
            f"{state.receiver_packets} packets   last beat {fmt_age(now - state.receiver_last_beat)} ago"
        )
    extras = []
    if state.receiver_restarts:
        extras.append(f"receiver restarted {state.receiver_restarts}x")
    if state.lines_ignored:
        extras.append(f"{state.lines_ignored} junk lines ignored")
    if extras:
        lines.append("          " + ", ".join(extras))
    lines.append("")

    if not state.pods:
        lines.append("No pods heard yet. Is a pod powered on?")
        return "\n".join(lines)

    lines.append("Pod  Slots   " + "  ".join(BUTTON_NAMES) + "    Last packet   Loss 10s   Loss total   Packets")
    for pod_id in sorted(state.pods):
        t = state.pods[pod_id]
        first = (pod_id - 1) * 4
        slots = f"{first}-{first + 3}"
        age = t.age(now)
        flag = "" if age < POD_TIMEOUT_S else "   SILENT"
        if t.reboots:
            flag += f"   restarted {t.reboots}x"
        lines.append(
            f"{pod_id:3d}  {slots:<6}  {button_boxes(t.buttons)}    "
            f"{fmt_age(age):>9}     {fmt_pct(t.recent_loss(now)):>7}    {fmt_pct(t.total_loss()):>7}"
            f"     {t.received:7d}{flag}"
        )
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# Serial port
# ---------------------------------------------------------------------------

def find_receiver_port() -> tuple[str | None, list[str]]:
    """Return (port of the first CH340 found or None, descriptions of all ports)."""
    from serial.tools import list_ports

    ports = sorted(list_ports.comports(), key=lambda p: p.device)
    descriptions = [f"{p.device}  {p.description}" for p in ports]
    for p in ports:
        if p.vid == CH340_VID and p.pid == CH340_PID:
            return p.device, descriptions
    return None, descriptions


def open_serial(port: str):
    import serial

    ser = serial.Serial()
    ser.port = port
    ser.baudrate = BAUD
    ser.timeout = 0.05
    # Keep DTR/RTS released so opening the port doesn't hold the board in reset.
    ser.dtr = False
    ser.rts = False
    ser.open()
    return ser


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def setup_console() -> None:
    if sys.platform == "win32":
        import os
        os.system("")  # turns on ANSI escape codes in the classic Windows console
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except (AttributeError, ValueError):
        pass


MONITOR_REFRESH_S = 0.1  # 10 redraws a second

CLEAR = "\x1b[H\x1b[2J"  # cursor home + clear screen (first draw only)
HOME = "\x1b[H"           # cursor home
EOL = "\x1b[K"            # clear the rest of this line
EOS = "\x1b[J"            # clear the rest of the screen


def frame(text: str, first: bool) -> str:
    """Redraw in place: overwriting beats clearing, which flickers on Windows."""
    body = "\n".join(line + EOL for line in text.split("\n"))
    return (CLEAR if first else HOME) + body + "\n" + EOS


def run(args: argparse.Namespace) -> int:
    import serial

    port = args.port
    if port is None:
        port, descriptions = find_receiver_port()
        if port is None:
            print("Couldn't find the receiver (a CH340 USB-serial device, ID 1A86:7523).")
            print("Is it plugged in with a data cable? Ports seen:" if descriptions else
                  "No serial ports at all. Is it plugged in with a data cable?")
            for d in descriptions:
                print("   ", d)
            print("Or choose one by hand: --port COM5  /  --port /dev/cu.usbserial-XXXX")
            return 1

    try:
        ser = open_serial(port)
    except serial.SerialException as e:
        print(f"Couldn't open {port}: {e}")
        print("If it says busy or access denied: close the Arduino Serial Monitor or any other bridge.")
        return 1

    print(f"Reading the receiver on {port} at {BAUD} baud. Ctrl+C to quit.")
    state = BridgeState()
    shown: dict[int, int] = {}  # log mode: last buttons printed per pod
    next_draw = time.monotonic()
    first_draw = True
    try:
        while True:
            raw = ser.readline()  # returns b"" after the 50 ms timeout
            now = time.monotonic()
            if raw:
                rec, kind = state.handle_line(raw, now)
                if args.raw:
                    print(raw.decode("ascii", "replace").rstrip())
                elif not args.monitor and kind in (FIRST, NEW, REBOOT):
                    # Log mode: one line per button change, not per heartbeat.
                    if kind != NEW or shown.get(rec.pod) != rec.buttons:
                        shown[rec.pod] = rec.buttons
                        note = {FIRST: "  (first packet)", REBOOT: "  (pod restarted)"}.get(kind, "")
                        print(f"pod {rec.pod}: {held_names(rec.buttons):<14} bits={rec.buttons:<2} seq={rec.seq}{note}")
            if args.monitor and now >= next_draw:
                next_draw = now + MONITOR_REFRESH_S
                sys.stdout.write(frame(render_table(state, now, port), first_draw))
                first_draw = False
                sys.stdout.flush()
    except serial.SerialException as e:
        print(f"\nLost the receiver on {port}: {e}")
        print("Plug it back in and start the bridge again (M6 makes this automatic).")
        return 1
    except KeyboardInterrupt:
        print("\nBye.")
        return 0
    finally:
        ser.close()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Read the One Button receiver over USB serial.")
    parser.add_argument("--port", help="serial port, e.g. COM5 or /dev/cu.usbserial-1410 (default: find the CH340)")
    parser.add_argument("--monitor", action="store_true", help="show a live table of pods, refreshed 10 times a second")
    parser.add_argument("--raw", action="store_true", help="print every serial line exactly as received")
    parser.add_argument("--list-ports", action="store_true", help="list serial ports and exit")
    args = parser.parse_args(argv)

    setup_console()
    if args.list_ports:
        port, descriptions = find_receiver_port()
        for d in descriptions or ["(no serial ports)"]:
            print(d)
        print(f"Receiver: {port}" if port else "Receiver: not found")
        return 0
    return run(args)


if __name__ == "__main__":
    sys.exit(main())
