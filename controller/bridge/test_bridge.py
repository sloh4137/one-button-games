"""Tests for bridge.py. No hardware needed: run `pytest` in this folder."""

import pytest

import json
import socket
from pathlib import Path

from bridge import (
    DUPLICATE, FIRST, NEW, REBOOT, STALE,
    BridgeState, FakeReceiver, PodPacket, PodTracker, ReceiverBeat, SerialSource, UdpOut,
    button_boxes, parse_line, pod_message, render_table, seq_diff, status_message,
)

FIRMWARE = Path(__file__).resolve().parent.parent / "firmware"


# --- parse_line --------------------------------------------------------------

@pytest.mark.parametrize("line, expected", [
    ("S 1 1042 5", PodPacket(1, 1042, 5)),
    ("S 1 1042 5\r\n", PodPacket(1, 1042, 5)),
    (b"S 8 65535 15\r\n", PodPacket(8, 65535, 15)),
    ("S 10 0 0", PodPacket(10, 0, 0)),          # Uno hub pod ids are 10+
    ("R 61000 2034", ReceiverBeat(61000, 2034)),
    (b"R 0 0\n", ReceiverBeat(0, 0)),
])
def test_parse_good_lines(line, expected):
    assert parse_line(line) == expected


@pytest.mark.parametrize("line", [
    "",
    "\r\n",
    "# receiver ready, MAC E8:DB:84:9B:AF:72, channel 1",
    "S 1 1042",          # missing field
    "S 1 1042 5 9",      # extra field
    "S 0 1 0",           # pod 0 doesn't exist
    "S 1 65536 0",       # seq too big
    "S 1 -1 0",
    "S 1 5 16",          # only 4 buttons
    "S one 5 1",
    "s 1 5 1",           # lowercase
    "R 100",
    "R -5 3",
    "S 1 10 2S 1 11 2",  # two lines glued together
])
def test_parse_rejects_junk(line):
    assert parse_line(line) is None


@pytest.mark.parametrize("raw", [
    b"\x00\xff\xfe\x8a",                         # binary noise
    b"\xe0\x9c\x02\x8c\x8cl\x8c\xe0\x1c",        # what 74880-baud boot text looks like at 115200
    b" ets Jan  8 2013,rst cause:2, boot mode:(3,6)",
    b"S 1 \xff42 5",                             # garbage inside a line
])
def test_parse_survives_boot_garbage(raw):
    assert parse_line(raw) is None


# --- seq_diff ----------------------------------------------------------------

@pytest.mark.parametrize("new, old, expected", [
    (5, 4, 1),
    (4, 5, -1),
    (7, 7, 0),
    (0, 65535, 1),       # wraparound
    (2, 65534, 4),
    (65535, 0, -1),      # older, across the wrap
    (100, 65500, 136),
])
def test_seq_diff(new, old, expected):
    assert seq_diff(new, old) == expected


# --- PodTracker ----------------------------------------------------------------

def feed(tracker, seqs, start=0.0, step=0.03, buttons=0):
    """Feed seqs at 30 ms intervals. Returns the list of kinds."""
    kinds = []
    for i, s in enumerate(seqs):
        kinds.append(tracker.update(PodPacket(tracker.pod, s, buttons), start + i * step))
    return kinds


def test_tracker_counts_and_drops_burst_repeats():
    t = PodTracker(1)
    kinds = feed(t, [10, 10, 10, 11, 12, 12])
    assert kinds == [FIRST, DUPLICATE, DUPLICATE, NEW, NEW, DUPLICATE]
    assert t.received == 3
    assert t.missed == 0
    assert t.total_loss() == 0.0


def test_tracker_counts_gaps_as_loss():
    t = PodTracker(1)
    feed(t, [1, 2, 5, 6])  # 3 and 4 never arrived
    assert t.received == 4
    assert t.missed == 2
    assert t.total_loss() == pytest.approx(2 / 6)


def test_tracker_wraparound_is_not_loss():
    t = PodTracker(1)
    kinds = feed(t, [65534, 65535, 0, 1])
    assert kinds == [FIRST, NEW, NEW, NEW]
    assert t.missed == 0


def test_tracker_ignores_a_stale_packet():
    t = PodTracker(1)
    feed(t, [20, 21], buttons=0)
    assert t.update(PodPacket(1, 19, 15), 0.07) == STALE
    assert t.buttons == 0          # the old packet didn't change state
    assert t.seq == 21


def test_tracker_reboot_after_silence():
    t = PodTracker(1)
    feed(t, [500, 501])
    assert t.update(PodPacket(1, 1, 0), 0.03 + 1.5) == REBOOT
    assert t.seq == 1
    assert t.missed == 0           # a restart isn't packet loss
    assert t.reboots == 1


def test_tracker_quick_reboot_from_repeated_low_seqs():
    # Pod restarts in under a second: low seqs keep coming without a silence.
    t = PodTracker(1)
    feed(t, [500, 501])
    kinds = feed(t, [1, 2, 3, 4, 5], start=0.3)
    assert kinds == [STALE, STALE, STALE, REBOOT, NEW]
    assert t.seq == 5


def test_tracker_recent_loss_forgets_old_gaps():
    t = PodTracker(1)
    feed(t, [1, 3])                            # 1 missed near t=0
    feed(t, range(4, 10), start=20.0)          # clean, 20 s later
    assert t.recent_loss(20.2) == 0.0
    assert t.total_loss() > 0


# --- BridgeState -------------------------------------------------------------

def test_state_mixed_stream():
    s = BridgeState()
    lines = [
        b"\xe0\x9c\x02\x8c junk",
        b"# receiver ready",
        b"R 1000 0",
        b"S 1 7 0", b"S 1 7 0", b"S 1 7 0",
        b"S 2 3 5",
        b"S 1 8 1",
    ]
    for i, line in enumerate(lines):
        s.handle_line(line, i * 0.01)
    assert sorted(s.pods) == [1, 2]
    assert s.pods[1].buttons == 1
    assert s.pods[2].buttons == 5
    assert s.receiver_packets == 0
    assert s.lines_ignored == 1    # "#" lines aren't counted as junk
    assert s.receiver_ok(1.0)
    assert not s.receiver_ok(10.0)


def test_state_notices_receiver_restart():
    s = BridgeState()
    s.handle_line("R 50000 900", 0.0)
    s.handle_line("R 1000 3", 1.0)
    assert s.receiver_restarts == 1


def test_render_table_smoke():
    s = BridgeState()
    assert "No pods heard yet" in render_table(s, 0.0, "COM5")
    s.handle_line("R 1000 10", 0.0)
    s.handle_line("S 1 7 5", 0.0)
    s.handle_line("S 2 7 0", 0.0)
    text = render_table(s, 0.5, "COM5")
    assert "■   □   ■   □" in text      # pod 1, D1 + D5
    assert "4-7" in text             # pod 2's slots
    assert "SILENT" in text          # 500 ms since the last packet


def test_button_boxes():
    assert button_boxes(0) == "□   □   □   □"
    assert button_boxes(15) == "■   ■   ■   ■"
    assert button_boxes(0b1000) == "□   □   □   ■"


# --- M6: more tracker rules ------------------------------------------------------

def test_tracker_long_silence_gap_is_not_loss():
    # Receiver unplugged for 5 s: the pod's seq moved on ~166, but that isn't radio loss.
    t = PodTracker(1)
    feed(t, [100, 101])
    assert t.update(PodPacket(1, 267, 0), 5.0) == NEW
    assert t.missed == 0


def test_tracker_quick_reboot_that_looks_ahead_via_wraparound():
    # Old seq 40000, pod restarts at 1: 1 is "ahead" of 40000 by 25537 after wraparound.
    t = PodTracker(1)
    feed(t, [40000, 40001])
    assert t.update(PodPacket(1, 1, 0), 0.4) == REBOOT
    assert t.missed == 0
    assert t.reboots == 1


# --- M6: UDP messages ------------------------------------------------------------

def test_pod_message():
    assert pod_message(PodPacket(1, 1042, 5)) == {"t": "pod", "pod": 1, "seq": 1042, "buttons": 5}


def test_status_message():
    s = BridgeState()
    s.handle_line("R 1000 3", 0.0)
    s.handle_line("S 1 1 0", 0.0)
    s.handle_line("S 1 3 0", 0.03)     # seq 2 lost
    s.handle_line("S 2 9 4", 0.0)
    msg = status_message(s, 0.05, connected=True)
    assert msg["t"] == "status"
    assert msg["receiver_ok"] is True
    assert msg["pods"]["1"] == {"age_ms": 20, "loss": round(1 / 3, 4)}
    assert msg["pods"]["2"]["age_ms"] == 50
    assert status_message(s, 0.05, connected=False)["receiver_ok"] is False
    json.dumps(msg)  # must be plain JSON


def test_udp_out_sends_compact_json():
    rx = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    rx.bind(("127.0.0.1", 0))
    rx.settimeout(1.0)
    out = UdpOut("127.0.0.1", rx.getsockname()[1])
    try:
        out.send(pod_message(PodPacket(3, 7, 9)))
        data, _ = rx.recvfrom(2048)
        assert data == b'{"t":"pod","pod":3,"seq":7,"buttons":9}'
        assert out.sent == 1
    finally:
        out.close()
        rx.close()


def test_udp_out_with_nobody_listening_is_fine():
    out = UdpOut("127.0.0.1", 9)  # nothing listens on port 9
    out.send({"t": "status"})
    out.close()


# --- M6: fake pods ----------------------------------------------------------------

def run_fake(n_pods, seconds, step=0.002, seed=1):
    fake = FakeReceiver(n_pods, seed=seed, now=0.0)
    state = BridgeState()
    kinds = []
    now = 0.0
    while now < seconds:
        for line in fake.poll(now):
            kinds.append(state.handle_line(line, now)[1])
        now += step
    return fake, state, kinds, now


def test_fake_traffic_looks_like_real_pods():
    fake, state, kinds, now = run_fake(8, 10.0)
    assert sorted(state.pods) == list(range(1, 9))
    for pod in fake.pods:
        t = state.pods[pod.pod]
        assert t.buttons == pod.buttons   # bridge agrees with what was "pressed"
        assert t.missed == 0              # nothing is lost in the fake
        assert t.age(now) < 0.05          # heartbeats keep coming
        assert 250 < t.received < 450     # ~33 a second for 10 s, plus changes
    assert DUPLICATE in kinds             # bursts send repeats...
    assert state.receiver_ok(now)         # ...and R lines arrive
    assert all(k != STALE and k != REBOOT for k in kinds)


def test_fake_bursts_share_seq_and_buttons_change():
    fake = FakeReceiver(1, seed=2, now=0.0)
    seen_burst = False
    changes = 0
    last = 0
    now = 0.0
    while now < 5.0:
        lines = [l for l in fake.poll(now) if l.startswith(b"S")]
        if len(lines) == 3:
            assert lines[0] == lines[1] == lines[2]
            seen_burst = True
        for l in lines:
            bits = parse_line(l).buttons
            changes += bits != last
            last = bits
        now += 0.002
    assert seen_burst
    assert changes >= 3


# --- M6: reconnecting ---------------------------------------------------------

class FakeSerial:
    def __init__(self, lines):
        self.lines = list(lines)
        self.closed = False

    def readline(self):
        if not self.lines:
            raise OSError("device unplugged")  # what pyserial raises (SerialException)
        return self.lines.pop(0)

    def close(self):
        self.closed = True


def test_serial_source_reconnects():
    plugged = {"port": None}
    opened = []

    def finder():
        return plugged["port"], []

    def opener(port):
        ser = FakeSerial([b"S 1 1 0", b"S 1 2 0"])
        opened.append(ser)
        return ser

    logs = []
    src = SerialSource(finder=finder, opener=opener, log=logs.append)
    src.next_try = 0.0

    assert src.read_lines(0.0) == []           # not plugged in
    assert not src.connected
    assert "not found" in logs[-1]

    plugged["port"] = "COM5"
    assert src.read_lines(0.5) == []           # too soon to retry
    assert not src.connected
    assert src.read_lines(1.0) == [b"S 1 1 0"]  # retried, connected, read
    assert src.connected and src.port == "COM5"
    assert src.read_lines(1.1) == [b"S 1 2 0"]
    assert src.read_lines(1.2) == []           # unplugged mid-read
    assert not src.connected and opened[0].closed
    assert "lost the receiver" in logs[-1]

    assert src.read_lines(2.2) == [b"S 1 1 0"]  # plugged back in
    assert "reconnected" in logs[-1]


def test_serial_source_retries_a_busy_port():
    def opener(port):
        raise OSError("Access is denied")
    logs = []
    src = SerialSource(port="COM5", opener=opener, log=logs.append)
    src.read_lines(0.0)
    src.read_lines(1.0)
    assert not src.connected
    assert len(logs) == 1                      # same problem logged once, not every second
    assert "Serial Monitor" in logs[0]


# --- M6: firmware copies ----------------------------------------------------------

def test_protocol_h_copies_are_identical():
    pod = (FIRMWARE / "pod" / "protocol.h").read_bytes()
    receiver = (FIRMWARE / "receiver" / "protocol.h").read_bytes()
    assert pod == receiver, (
        "firmware/pod/protocol.h and firmware/receiver/protocol.h differ. "
        "Copy the one you changed over the other, then reflash ALL boards."
    )
