"""bridge.py: reads button packets from the USB receiver (see plans/controller-plan.md).

Finds the receiver, parses its serial lines, drops burst repeats and stale
packets, and sends each new pod state to Godot as UDP JSON on 127.0.0.1:4242.
If the receiver is unplugged it keeps retrying every second.

    py bridge.py --monitor              # Windows (Mac: python3 bridge.py ...)
    py bridge.py --port COM5 --monitor  # choose the port by hand
    py bridge.py --fake 5 --monitor     # 5 invented pods, no hardware needed

Serial lines from the receiver (115200 baud, one per line):
    S <pod> <seq> <buttons>     a pod packet, e.g. "S 1 1042 5"
    R <uptime_ms> <packets>     receiver heartbeat, once a second
    # anything                  log line
Anything else (boot garbage, half lines) is ignored on purpose.

UDP messages to Godot (one JSON object per datagram):
    {"t":"pod","pod":1,"seq":1042,"buttons":5}          every new pod packet
    {"t":"status","receiver_ok":true,"pods":{"1":{"age_ms":12,"loss":0.004}}}
                                                        every 250 ms
"""

from __future__ import annotations

import argparse
import json
import random
import socket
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
MAX_SEQ_JUMP = 500        # a bigger jump forward (15 s of packets) = the pod restarted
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
            if d > MAX_SEQ_JUMP:
                # Can't be real: a restarted pod whose low seq looks "ahead"
                # because of wraparound.
                kind, gap = REBOOT, 0
                self.reboots += 1
            elif d > 0:
                # After a long silence (out of range, receiver unplugged) the gap
                # isn't radio loss we can measure, so just pick up from here.
                kind, gap = NEW, (d - 1 if silent_for <= REBOOT_SILENCE_S else 0)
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


def render_table(state: BridgeState, now: float, source: str,
                 udp: str = "", connected: bool = True) -> str:
    lines = [f"One Button bridge   {source}   (Ctrl+C to quit)"]
    if udp:
        lines.append(udp)
    lines.append("")
    if not connected:
        lines.append("Receiver: NOT CONNECTED, retrying every second. Plug it in (data cable).")
    elif state.receiver_last_beat is None:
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
# Sources: where serial lines come from
# ---------------------------------------------------------------------------

class SerialSource:
    """The real receiver. Reconnects by itself: unplugging it is not fatal."""

    RETRY_S = 1.0

    def __init__(self, port: str | None = None, finder=None, opener=None, log=print):
        self.fixed_port = port
        self.finder = finder or find_receiver_port
        self.opener = opener or open_serial
        self.log = log
        self.ser = None
        self.port = port
        self.next_try = 0.0
        self.problem = ""  # last reason we're not connected, logged once
        self.connects = 0

    @property
    def connected(self) -> bool:
        return self.ser is not None

    def label(self) -> str:
        if self.connected:
            return f"receiver on {self.port}"
        return f"receiver: {self.problem or 'connecting...'}"

    def _not_connected(self, why: str, now: float) -> None:
        self.next_try = now + self.RETRY_S
        if why != self.problem:
            self.problem = why
            self.log(f"{why} (retrying every second)")

    def _try_open(self, now: float) -> None:
        port = self.fixed_port
        if port is None:
            port, _ = self.finder()
            if port is None:
                self._not_connected("receiver not found: is it plugged in with a data cable?", now)
                return
        try:
            self.ser = self.opener(port)
        except OSError as e:  # serial.SerialException is an OSError
            text = str(e)
            busy = any(w in text.lower() for w in ("denied", "busy", "permission"))
            hint = " Close the Arduino Serial Monitor (or another bridge)." if busy else ""
            self._not_connected(f"couldn't open {port}: {text}.{hint}", now)
            return
        self.port = port
        self.problem = ""
        self.connects += 1
        self.log(f"connected to the receiver on {port}"
                 + (" (reconnected)" if self.connects > 1 else ""))

    def read_lines(self, now: float) -> list[bytes]:
        """At most one line; waits up to ~50 ms so the main loop doesn't spin."""
        if self.ser is None:
            if now < self.next_try:
                time.sleep(min(0.05, self.next_try - now))
                return []
            self._try_open(now)
            if self.ser is None:
                return []
        try:
            raw = self.ser.readline()  # b"" after the 50 ms timeout
        except OSError as e:
            try:
                self.ser.close()
            except OSError:
                pass
            self.ser = None
            self._not_connected(f"lost the receiver on {self.port}: {e}", now)
            return []
        return [raw] if raw else []

    def close(self) -> None:
        if self.ser is not None:
            self.ser.close()
            self.ser = None


class FakePod:
    def __init__(self, pod: int, rng: random.Random, now: float):
        self.pod = pod
        self.seq = rng.randrange(0x10000)  # like a real pod, start anywhere
        self.buttons = 0
        self.next_toggle = [now + rng.uniform(0.2, 2.0) for _ in range(NUM_BUTTONS)]
        self.next_heartbeat = now


class FakeReceiver:
    """Invents N pods that press and hold random buttons, and prints the same
    S/R lines as the real receiver (bursts of 3, 30 ms heartbeats), so the rest
    of the bridge can't tell the difference."""

    HEARTBEAT_S = 0.03
    connected = True

    def __init__(self, n_pods: int, seed: int | None = None, now: float | None = None):
        self.rng = random.Random(seed)
        now = time.monotonic() if now is None else now
        self.start = now
        self.pods = [FakePod(i + 1, self.rng, now) for i in range(n_pods)]
        self.packets = 0
        self.next_beat = now

    def label(self) -> str:
        return f"FAKE: {len(self.pods)} pods ({4 * len(self.pods)} players), no hardware"

    def poll(self, now: float) -> list[bytes]:
        """All lines due at time 'now'."""
        out = []
        for p in self.pods:
            changed = False
            for i in range(NUM_BUTTONS):
                if now >= p.next_toggle[i]:
                    p.buttons ^= 1 << i
                    changed = True
                    held = p.buttons & (1 << i)
                    p.next_toggle[i] = now + (self.rng.uniform(0.1, 1.5) if held
                                              else self.rng.uniform(0.3, 3.0))
            if changed:
                copies = 3
            elif now >= p.next_heartbeat:
                copies = 1
            else:
                continue
            p.seq = (p.seq + 1) & 0xFFFF
            p.next_heartbeat = now + self.HEARTBEAT_S
            line = f"S {p.pod} {p.seq} {p.buttons}".encode()
            out.extend([line] * copies)
            self.packets += copies
        if now >= self.next_beat:
            out.append(f"R {int((now - self.start) * 1000)} {self.packets}".encode())
            self.next_beat = now + 1.0
        return out

    def read_lines(self, now: float) -> list[bytes]:
        lines = self.poll(now)
        if not lines:
            time.sleep(0.002)
        return lines

    def close(self) -> None:
        pass


# ---------------------------------------------------------------------------
# UDP to Godot
# ---------------------------------------------------------------------------

STATUS_INTERVAL_S = 0.25


def pod_message(pkt: PodPacket) -> dict:
    return {"t": "pod", "pod": pkt.pod, "seq": pkt.seq, "buttons": pkt.buttons}


def status_message(state: BridgeState, now: float, connected: bool) -> dict:
    pods = {}
    for pod_id in sorted(state.pods):
        t = state.pods[pod_id]
        loss = t.recent_loss(now)
        pods[str(pod_id)] = {"age_ms": int(t.age(now) * 1000),
                             "loss": round(loss, 4) if loss is not None else 0.0}
    return {"t": "status", "receiver_ok": connected and state.receiver_ok(now), "pods": pods}


class UdpOut:
    """Fire-and-forget JSON datagrams. Nothing listening is fine: they're dropped."""

    def __init__(self, host: str = "127.0.0.1", port: int = 4242):
        self.addr = (host, port)
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sent = 0
        self.errors = 0

    def send(self, msg: dict) -> None:
        data = json.dumps(msg, separators=(",", ":")).encode()
        try:
            self.sock.sendto(data, self.addr)
            self.sent += 1
        except OSError:
            self.errors += 1

    def label(self) -> str:
        err = f", {self.errors} send errors" if self.errors else ""
        return f"UDP -> {self.addr[0]}:{self.addr[1]}   {self.sent} messages sent{err}"

    def close(self) -> None:
        self.sock.close()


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
    # In monitor mode the table shows connection problems; printing would scroll it.
    log = (lambda msg: None) if args.monitor else (lambda msg: print(f"[bridge] {msg}"))

    if args.fake:
        source = FakeReceiver(args.fake)
    else:
        source = SerialSource(args.port, log=log)
    udp = UdpOut(args.udp_host, args.udp_port)

    print(f"{source.label()}; sending to Godot at {args.udp_host}:{args.udp_port}. Ctrl+C to quit.")
    state = BridgeState()
    shown: dict[int, int] = {}  # log mode: last buttons printed per pod
    next_status = next_draw = time.monotonic()
    first_draw = True
    try:
        while True:
            lines = source.read_lines(time.monotonic())
            now = time.monotonic()
            for raw in lines:
                rec, kind = state.handle_line(raw, now)
                if kind in (FIRST, NEW, REBOOT):
                    udp.send(pod_message(rec))
                if args.raw:
                    print(raw.decode("ascii", "replace").rstrip())
                elif not args.monitor and kind in (FIRST, NEW, REBOOT):
                    # Log mode: one line per button change, not per heartbeat.
                    if kind != NEW or shown.get(rec.pod) != rec.buttons:
                        shown[rec.pod] = rec.buttons
                        note = {FIRST: "  (first packet)", REBOOT: "  (pod restarted)"}.get(kind, "")
                        print(f"pod {rec.pod}: {held_names(rec.buttons):<14} bits={rec.buttons:<2} seq={rec.seq}{note}")
            if now >= next_status:
                next_status = now + STATUS_INTERVAL_S
                udp.send(status_message(state, now, source.connected))
            if args.monitor and now >= next_draw:
                next_draw = now + MONITOR_REFRESH_S
                table = render_table(state, now, source.label(), udp.label(), source.connected)
                sys.stdout.write(frame(table, first_draw))
                sys.stdout.flush()
                first_draw = False
    except KeyboardInterrupt:
        print("\nBye.")
        return 0
    finally:
        source.close()
        udp.close()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Pass One Button pod presses from the USB receiver to Godot.")
    parser.add_argument("--port", help="serial port, e.g. COM5 or /dev/cu.usbserial-1410 (default: find the CH340)")
    parser.add_argument("--monitor", action="store_true", help="show a live table of pods, refreshed 10 times a second")
    parser.add_argument("--raw", action="store_true", help="print every serial line exactly as received")
    parser.add_argument("--fake", type=int, metavar="N", choices=range(1, 9),
                        help="no hardware: invent N pods (1-8) pressing random buttons")
    parser.add_argument("--udp-host", default="127.0.0.1", help="where Godot listens (default 127.0.0.1)")
    parser.add_argument("--udp-port", type=int, default=4242, help="Godot's UDP port (default 4242)")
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
