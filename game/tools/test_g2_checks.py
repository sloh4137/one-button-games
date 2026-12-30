"""Automated verification checks for Milestone G2 (pitch math, input map, UDP protocol).

Run with:
    python3 -m unittest game/tools/test_g2_checks.py -v
"""

from __future__ import annotations

import math
import pathlib
import re
import sys
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
MUSIC_SCALE_GD = REPO_ROOT / "game" / "core" / "music_scale.gd"
BUTTON_HUB_GD = REPO_ROOT / "game" / "autoload" / "button_hub.gd"
PROJECT_GODOT = REPO_ROOT / "game" / "project.godot"

sys.path.insert(0, str(REPO_ROOT / "controller" / "bridge"))
import bridge  # noqa: E402

NOTE_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
OCTAVE_ORDER = [4, 5, 3, 6]


def parse_presets_from_gd() -> dict[str, list[int]]:
    src = MUSIC_SCALE_GD.read_text(encoding="utf-8")
    m_block = re.search(r"const PRESETS: Dictionary = \{(.*?)\}", src, re.S)
    assert m_block is not None, "PRESETS block not found in music_scale.gd"
    presets: dict[str, list[int]] = {}
    for m in re.finditer(r'"([a-z_]+)":\s*\[([0-9,\s]+)\]', m_block.group(1)):
        presets[m.group(1)] = [int(x.strip()) for x in m.group(2).split(",")]
    return presets


def midi_to_hz(midi: int) -> float:
    return 440.0 * (2.0 ** ((midi - 69) / 12.0))


def midi_to_note_name(midi: int) -> str:
    return f"{NOTE_NAMES[midi % 12]}{(midi // 12) - 1}"


def degree_to_midi(root: int, steps: list[int], degree: int, octave: int = 4) -> int:
    length = len(steps)
    oct_shift = math.floor(degree / length)
    idx = degree % length
    return 12 * (octave + 1 + oct_shift) + (root % 12) + steps[idx]


def slot_to_midi(root: int, steps: list[int], slot: int, mode: str) -> int:
    if slot == 32:
        return degree_to_midi(root, steps, 0, 6)
    length = len(steps)
    if mode == "PER_POD":
        pod_idx = slot // 4
        btn_idx = slot % 4
        return degree_to_midi(root, steps, pod_idx % length, OCTAVE_ORDER[btn_idx])
    degree = slot % length
    oct_idx = (slot // length) % len(OCTAVE_ORDER)
    return degree_to_midi(root, steps, degree, OCTAVE_ORDER[oct_idx])


class TestMusicScalePitchMath(unittest.TestCase):
    def setUp(self) -> None:
        self.presets = parse_presets_from_gd()

    def test_all_seven_presets_present_and_match_spec(self) -> None:
        expected = {
            "major": [0, 2, 4, 5, 7, 9, 11],
            "natural_minor": [0, 2, 3, 5, 7, 8, 10],
            "major_pentatonic": [0, 2, 4, 7, 9],
            "minor_pentatonic": [0, 3, 5, 7, 10],
            "blues": [0, 3, 5, 6, 7, 10],
            "mixolydian": [0, 2, 4, 5, 7, 9, 10],
            "whole_tone": [0, 2, 4, 6, 8, 10],
        }
        self.assertEqual(self.presets, expected)

    def test_a4_and_c4_reference_frequencies(self) -> None:
        major = self.presets["major"]
        c4_midi = degree_to_midi(0, major, 0, 4)
        a4_midi = degree_to_midi(0, major, 5, 4)
        self.assertEqual(c4_midi, 60)
        self.assertEqual(a4_midi, 69)
        self.assertAlmostEqual(midi_to_hz(a4_midi), 440.0, places=6)
        self.assertAlmostEqual(midi_to_hz(c4_midi), 261.625565, places=4)
        self.assertEqual(midi_to_note_name(c4_midi), "C4")
        self.assertEqual(midi_to_note_name(a4_midi), "A4")

    def test_every_preset_note_names_in_c(self) -> None:
        expected_notes = {
            "major": ["C4", "D4", "E4", "F4", "G4", "A4", "B4"],
            "natural_minor": ["C4", "D4", "D#4", "F4", "G4", "G#4", "A#4"],
            "major_pentatonic": ["C4", "D4", "E4", "G4", "A4"],
            "minor_pentatonic": ["C4", "D#4", "F4", "G4", "A#4"],
            "blues": ["C4", "D#4", "F4", "F#4", "G4", "A#4"],
            "mixolydian": ["C4", "D4", "E4", "F4", "G4", "A4", "A#4"],
            "whole_tone": ["C4", "D4", "E4", "F#4", "G#4", "A#4"],
        }
        for name, want in expected_notes.items():
            steps = self.presets[name]
            got = [midi_to_note_name(degree_to_midi(0, steps, i, 4)) for i in range(len(steps))]
            self.assertEqual(got, want, f"Preset {name} mismatch")

    def test_transposed_roots(self) -> None:
        # D minor pentatonic (root=2)
        d_min_pent = self.presets["minor_pentatonic"]
        got = [midi_to_note_name(degree_to_midi(2, d_min_pent, i, 4)) for i in range(len(d_min_pent))]
        self.assertEqual(got, ["D4", "F4", "G4", "A4", "C5"])
        self.assertAlmostEqual(midi_to_hz(degree_to_midi(2, d_min_pent, 3, 4)), 440.0, places=6)

        # G mixolydian (root=7)
        g_mix = self.presets["mixolydian"]
        got_g = [midi_to_note_name(degree_to_midi(7, g_mix, i, 4)) for i in range(len(g_mix))]
        self.assertEqual(got_g, ["G4", "A4", "B4", "C5", "D5", "E5", "F5"])

    def test_slot_note_modes_and_octave_range(self) -> None:
        major = self.presets["major"]
        # PER_PLAYER: slots 0..6 -> C4..B4, slots 7..13 -> C5..B5, slots 14..20 -> C3..B3, 21..27 -> C6..B6
        self.assertEqual(
            [midi_to_note_name(slot_to_midi(0, major, s, "PER_PLAYER")) for s in range(7)],
            ["C4", "D4", "E4", "F4", "G4", "A4", "B4"],
        )
        self.assertEqual(midi_to_note_name(slot_to_midi(0, major, 7, "PER_PLAYER")), "C5")
        self.assertEqual(midi_to_note_name(slot_to_midi(0, major, 14, "PER_PLAYER")), "C3")
        self.assertEqual(midi_to_note_name(slot_to_midi(0, major, 21, "PER_PLAYER")), "C6")

        # PER_POD: Pod 1 = C4 C5 C3 C6; Pod 2 = D4 D5 D3 D6; Pod 8 wraps to C
        self.assertEqual(
            [midi_to_note_name(slot_to_midi(0, major, s, "PER_POD")) for s in range(4)],
            ["C4", "C5", "C3", "C6"],
        )
        self.assertEqual(
            [midi_to_note_name(slot_to_midi(0, major, s, "PER_POD")) for s in range(4, 8)],
            ["D4", "D5", "D3", "D6"],
        )
        self.assertEqual(
            [midi_to_note_name(slot_to_midi(0, major, s, "PER_POD")) for s in range(28, 32)],
            ["C4", "C5", "C3", "C6"],
        )

        # TV speaker comfortable frequency range (~130 Hz to ~2000 Hz)
        for mode in ("PER_PLAYER", "PER_POD"):
            for s in range(32):
                hz = midi_to_hz(slot_to_midi(0, major, s, mode))
                self.assertGreaterEqual(hz, 130.0)
                self.assertLessEqual(hz, 2000.0)

        # Host slot = root two octaves up (C6)
        self.assertEqual(midi_to_note_name(slot_to_midi(0, major, 32, "PER_PLAYER")), "C6")


class TestInputMapAndButtonHub(unittest.TestCase):
    def test_32_player_keys_match_spec_and_disjoint_from_host(self) -> None:
        src = BUTTON_HUB_GD.read_text(encoding="utf-8")
        m = re.search(r"const SLOT_KEYCODES: Array\[Key\] = \[(.*?)\]", src, re.S)
        self.assertIsNotNone(m)
        keys = re.findall(r"KEY_[A-Z0-9_]+", m.group(1))
        expected = [
            "KEY_1", "KEY_2", "KEY_3", "KEY_4",
            "KEY_5", "KEY_6", "KEY_7", "KEY_8",
            "KEY_Q", "KEY_W", "KEY_E", "KEY_R",
            "KEY_T", "KEY_Y", "KEY_U", "KEY_I",
            "KEY_A", "KEY_S", "KEY_D", "KEY_F",
            "KEY_G", "KEY_H", "KEY_J", "KEY_K",
            "KEY_Z", "KEY_X", "KEY_C", "KEY_V",
            "KEY_B", "KEY_N", "KEY_M", "KEY_COMMA",
        ]
        self.assertEqual(keys, expected)
        self.assertEqual(len(set(keys)), 32)
        host_and_guard = {
            "KEY_UP", "KEY_DOWN", "KEY_LEFT", "KEY_RIGHT",
            "KEY_ENTER", "KEY_KP_ENTER", "KEY_BACKSPACE",
            "KEY_SPACE", "KEY_ESCAPE",
            "KEY_9", "KEY_0", "KEY_O", "KEY_P",
        }
        self.assertTrue(set(keys).isdisjoint(host_and_guard))

    def test_project_godot_host_and_locked_ui_actions(self) -> None:
        cfg = PROJECT_GODOT.read_text(encoding="utf-8")
        for action in (
            "host_up", "host_down", "host_left", "host_right", "host_confirm", "host_back",
            "ui_up", "ui_down", "ui_left", "ui_right", "ui_accept", "ui_cancel", "ui_select",
        ):
            self.assertRegex(cfg, rf"(?m)^{action}=\{{", f"Missing action {action} in project.godot")

        # Ensure Space (32) and Escape (4194305) never appear in [input]
        input_section = cfg.split("[input]", 1)[1].split("[rendering]", 1)[0]
        self.assertNotIn('"physical_keycode":32', input_section)
        self.assertNotIn('"keycode":32', input_section)
        self.assertNotIn('"physical_keycode":4194305', input_section)
        self.assertNotIn('"keycode":4194305', input_section)

    def test_udp_protocol_parity_with_bridge(self) -> None:
        hub_src = BUTTON_HUB_GD.read_text(encoding="utf-8")
        self.assertIn('const UDP_HOST: String = "127.0.0.1"', hub_src)
        self.assertIn("const UDP_PORT: int = 4242", hub_src)
        self.assertIn("const POD_TIMEOUT_S: float = 0.25", hub_src)

        # Feed FakeReceiver(8) packets through bridge.BridgeState and verify JSON schema
        rx = bridge.FakeReceiver(8, seed=42, now=100.0)
        state = bridge.BridgeState()
        pod_msgs = []
        for step in range(40):
            now = 100.0 + step * 0.05
            for raw in rx.poll(now):
                rec, kind = state.handle_line(raw, now)
                if kind in (bridge.FIRST, bridge.NEW, bridge.REBOOT):
                    pod_msgs.append(bridge.pod_message(rec))
        status_msg = bridge.status_message(state, 102.0, connected=True)

        self.assertGreater(len(pod_msgs), 0)
        seen_pods = set()
        for msg in pod_msgs:
            self.assertEqual(msg["t"], "pod")
            self.assertIn(msg["pod"], range(1, 9))
            self.assertIn(msg["buttons"], range(0, 16))
            seen_pods.add(msg["pod"])
        self.assertEqual(seen_pods, set(range(1, 9)))

        self.assertEqual(status_msg["t"], "status")
        self.assertTrue(status_msg["receiver_ok"])
        self.assertEqual(set(status_msg["pods"].keys()), {str(i) for i in range(1, 9)})

    def test_midgame_host_gamepad_hotplug_safety(self) -> None:
        hub_src = BUTTON_HUB_GD.read_text(encoding="utf-8")
        # Must defer joy_connection_changed and disconnect cleanly on exit.
        self.assertIn(
            "Input.joy_connection_changed.connect(_on_joy_connection_changed, CONNECT_DEFERRED)",
            hub_src,
        )
        self.assertIn(
            "Input.joy_connection_changed.disconnect(_on_joy_connection_changed)",
            hub_src,
        )
        # Must coalesce hot-plug events onto _process(), verify device is still connected,
        # and only update face actions when layout actually changes.
        self.assertIn("func _process_pending_joy_events(", hub_src)
        self.assertIn("connected_now: Array[int] = Input.get_connected_joypads()", hub_src)
        self.assertIn("if not connected_now.has(device_id):", hub_src)
        self.assertIn("func _sync_host_face_actions(", hub_src)
        self.assertIn("if nintendo == _applied_nintendo_layout:", hub_src)

        # Every scene listening to ButtonHub.host_gamepad_* must disconnect in _exit_tree
        # and guard UI mutations with is_inside_tree() + is_instance_valid().
        scene_paths = [
            REPO_ROOT / "game" / "scenes" / "join" / "join_screen.gd",
            REPO_ROOT / "game" / "scenes" / "tester" / "button_tester.gd",
            REPO_ROOT / "game" / "scenes" / "menu" / "menu.gd",
            REPO_ROOT / "game" / "core" / "minigame_shell.gd",
        ]
        for path in scene_paths:
            src = path.read_text(encoding="utf-8")
            self.assertIn(
                "host_gamepad_changed.disconnect(",
                src,
                f"{path.name} must disconnect host_gamepad_changed in _exit_tree()",
            )
            self.assertIn(
                "host_gamepad_disconnected.disconnect(",
                src,
                f"{path.name} must disconnect host_gamepad_disconnected in _exit_tree()",
            )
            self.assertIn(
                "is_instance_valid(",
                src,
                f"{path.name} must guard UI references with is_instance_valid()",
            )


if __name__ == "__main__":
    unittest.main()
