"""Tests for bridge.py. No hardware needed: run `pytest` in this folder."""

import pytest

from bridge import (
    DUPLICATE, FIRST, NEW, REBOOT, STALE,
    BridgeState, PodPacket, PodTracker, ReceiverBeat,
    button_boxes, parse_line, render_table, seq_diff,
)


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
