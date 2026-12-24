"""Automated verification checks for Milestone G3 (Players, identity rules, bots, F3 overlay).

Run with:
    python3 -m unittest game/tools/test_g3_checks.py -v
"""

from __future__ import annotations

import pathlib
import random
import re
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
PLAYERS_GD = REPO_ROOT / "game" / "autoload" / "players.gd"
PLAYER_GD = REPO_ROOT / "game" / "core" / "player.gd"
DEBUG_OVERLAY_GD = REPO_ROOT / "game" / "core" / "ui" / "debug_overlay.gd"
GAME_MANAGER_GD = REPO_ROOT / "game" / "autoload" / "game_manager.gd"
SFX_GD = REPO_ROOT / "game" / "autoload" / "sfx.gd"

NOTE_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
OCTAVE_ORDER = [4, 5, 3, 6]
C_MAJOR = [0, 2, 4, 5, 7, 9, 11]


def parse_ids_from_const_array(src: str, const_name: str) -> list[str]:
    m = re.search(rf"const {const_name}: Array\[Dictionary\] = \[(.*?)\]", src, re.S)
    assert m is not None, f"Could not find {const_name}"
    return re.findall(r'"id":\s*"([a-z0-9_]+)"', m.group(1))


class SimulatedPlayers:
    """Mirrors game/autoload/players.gd identity, join-on-press, full-pod, and note logic."""

    def __init__(self, colors: list[str], hats: list[str], rng: random.Random) -> None:
        self.colors = colors
        self.hats = hats
        self.rng = rng
        self.allow_join = True
        self.players: dict[int, dict] = {}
        self.pod_hats: dict[int, str] = {}
        self.pod_join_orders: dict[int, int] = {}
        self.next_join_order = 0
        self.next_pod_join_order = 0

    def on_slot_pressed(self, slot: int, is_bot: bool = False) -> None:
        if slot not in self.players:
            if not self.allow_join:
                return
            self.join_slot(slot, is_bot=is_bot)

    def join_slot(self, slot: int, is_bot: bool = False) -> dict:
        if slot in self.players:
            return self.players[slot]
        pod_id = (slot // 4) + 1
        btn_idx = slot % 4
        if pod_id not in self.pod_hats:
            used_hats = set(self.pod_hats.values())
            avail_hats = [h for h in self.hats if h not in used_hats]
            self.pod_hats[pod_id] = self.rng.choice(avail_hats)
            self.pod_join_orders[pod_id] = self.next_pod_join_order
            self.next_pod_join_order += 1
        used_colors = {p["color_id"] for p in self.players.values() if p["pod_id"] == pod_id}
        avail_colors = [c for c in self.colors if c not in used_colors]
        color_id = self.rng.choice(avail_colors)
        p = {
            "pid": slot,
            "pod_id": pod_id,
            "button_index": btn_idx,
            "color_id": color_id,
            "hat_id": self.pod_hats[pod_id],
            "join_order": self.next_join_order,
            "pod_join_order": self.pod_join_orders[pod_id],
            "is_bot": is_bot,
        }
        self.next_join_order += 1
        self.players[slot] = p
        return p

    def set_player_color(self, pid: int, color_id: str) -> int:
        p = self.players[pid]
        old = p["color_id"]
        swapped = -1
        for mate in self.players.values():
            if mate["pod_id"] == p["pod_id"] and mate["pid"] != pid and mate["color_id"] == color_id:
                mate["color_id"] = old
                swapped = mate["pid"]
                break
        p["color_id"] = color_id
        return swapped

    def set_pod_hat(self, pod_id: int, hat_id: str) -> int:
        old = self.pod_hats[pod_id]
        swapped = -1
        for other_pod, other_hat in list(self.pod_hats.items()):
            if other_pod != pod_id and other_hat == hat_id:
                swapped = other_pod
                break
        self.pod_hats[pod_id] = hat_id
        for p in self.players.values():
            if p["pod_id"] == pod_id:
                p["hat_id"] = hat_id
        if swapped >= 1:
            self.pod_hats[swapped] = old
            for p in self.players.values():
                if p["pod_id"] == swapped:
                    p["hat_id"] = old
        return swapped

    def is_pod_full(self, pod_id: int) -> bool:
        return sum(1 for p in self.players.values() if p["pod_id"] == pod_id) == 4

    def note_name(self, pid: int, mode: str, steps: list[int] = C_MAJOR, root: int = 0) -> str:
        p = self.players[pid]
        length = len(steps)
        if mode == "PER_POD":
            degree = p["pod_join_order"] % length
            octave = OCTAVE_ORDER[p["button_index"]]
        else:
            degree = p["join_order"] % length
            octave = OCTAVE_ORDER[(p["join_order"] // length) % len(OCTAVE_ORDER)]
        midi = 12 * (octave + 1) + root + steps[degree]
        return f"{NOTE_NAMES[midi % 12]}{(midi // 12) - 1}"


class TestG3PlayersAndOverlay(unittest.TestCase):
    def setUp(self) -> None:
        self.players_src = PLAYERS_GD.read_text(encoding="utf-8")
        self.colors = parse_ids_from_const_array(self.players_src, "COLOR_PALETTE")
        self.hats = parse_ids_from_const_array(self.players_src, "HAT_CATALOG")

    def test_palette_and_hat_catalog_sizes(self) -> None:
        self.assertEqual(len(self.colors), 12)
        self.assertEqual(len(set(self.colors)), 12)
        self.assertGreaterEqual(len(self.hats), 10)
        self.assertEqual(len(set(self.hats)), len(self.hats))
        self.assertIn("grapes", self.hats)
        self.assertIn("party", self.hats)

    def test_100_random_rolls_32_bots_identity_invariants(self) -> None:
        for roll in range(100):
            rng = random.Random(roll + 12345)
            sim = SimulatedPlayers(self.colors, self.hats, rng)
            order = list(range(32))
            rng.shuffle(order)
            for slot in order:
                sim.on_slot_pressed(slot, is_bot=True)

            self.assertEqual(len(sim.players), 32)
            # Every pod has a unique hat
            self.assertEqual(len(sim.pod_hats), 8)
            self.assertEqual(len(set(sim.pod_hats.values())), 8)

            # No two pod-mates share a color; all pod-mates share their pod's hat
            for pod_id in range(1, 9):
                mates = [p for p in sim.players.values() if p["pod_id"] == pod_id]
                self.assertEqual(len(mates), 4)
                self.assertEqual(len({m["color_id"] for m in mates}), 4, f"Roll {roll} pod {pod_id} duplicate color")
                self.assertEqual({m["hat_id"] for m in mates}, {sim.pod_hats[pod_id]})

    def test_join_on_press_only_and_full_pods(self) -> None:
        sim = SimulatedPlayers(self.colors, self.hats, random.Random(7))
        for s in (0, 1, 2, 3, 12, 14):
            sim.on_slot_pressed(s)
        self.assertEqual(set(sim.players.keys()), {0, 1, 2, 3, 12, 14})
        self.assertTrue(sim.is_pod_full(1))
        self.assertFalse(sim.is_pod_full(2))
        self.assertFalse(sim.is_pod_full(4))

        # When allow_join is false, new presses are never added
        sim.allow_join = False
        sim.on_slot_pressed(5)
        self.assertNotIn(5, sim.players)

    def test_swaps_preserve_invariants(self) -> None:
        sim = SimulatedPlayers(self.colors, self.hats, random.Random(9))
        for s in range(8):
            sim.on_slot_pressed(s)
        c0, c1 = sim.players[0]["color_id"], sim.players[1]["color_id"]
        self.assertEqual(sim.set_player_color(0, c1), 1)
        self.assertEqual((sim.players[0]["color_id"], sim.players[1]["color_id"]), (c1, c0))

        h1, h2 = sim.pod_hats[1], sim.pod_hats[2]
        self.assertEqual(sim.set_pod_hat(1, h2), 2)
        self.assertEqual((sim.pod_hats[1], sim.pod_hats[2]), (h2, h1))
        self.assertEqual({sim.players[s]["hat_id"] for s in range(4)}, {h2})
        self.assertEqual({sim.players[s]["hat_id"] for s in range(4, 8)}, {h1})

    def test_note_modes_per_player_and_per_pod(self) -> None:
        sim = SimulatedPlayers(self.colors, self.hats, random.Random(11))
        for s in range(32):
            sim.on_slot_pressed(s, is_bot=True)

        self.assertEqual(
            [sim.note_name(s, "PER_PLAYER") for s in range(8)],
            ["C4", "D4", "E4", "F4", "G4", "A4", "B4", "C5"],
        )
        self.assertEqual(sim.note_name(14, "PER_PLAYER"), "C3")
        self.assertEqual(sim.note_name(21, "PER_PLAYER"), "C6")

        self.assertEqual([sim.note_name(s, "PER_POD") for s in range(4)], ["C4", "C5", "C3", "C6"])
        self.assertEqual([sim.note_name(s, "PER_POD") for s in range(4, 8)], ["D4", "D5", "D3", "D6"])
        self.assertEqual([sim.note_name(s, "PER_POD") for s in range(28, 32)], ["C4", "C5", "C3", "C6"])

    def test_gdscript_files_and_shortcuts_wired(self) -> None:
        gm_src = GAME_MANAGER_GD.read_text(encoding="utf-8")
        self.assertIn("KEY_F3:", gm_src)
        self.assertIn("KEY_F4:", gm_src)
        self.assertIn("KEY_F5:", gm_src)
        self.assertIn("DebugOverlay.new()", gm_src)

        overlay_src = DEBUG_OVERLAY_GD.read_text(encoding="utf-8")
        self.assertIn("class_name DebugOverlay", overlay_src)
        self.assertIn("Players.get_player_note_name", overlay_src)
        self.assertIn("Players.validate_identity_invariants", overlay_src)

        sfx_src = SFX_GD.read_text(encoding="utf-8")
        self.assertIn("Players.get_player_midi", sfx_src)

        # Ensure no non-constant Packed*Array(...) calls inside const declarations
        for gd_path in (PLAYER_GD, PLAYERS_GD, DEBUG_OVERLAY_GD, GAME_MANAGER_GD, SFX_GD):
            src = gd_path.read_text(encoding="utf-8")
            for line in src.splitlines():
                if line.lstrip().startswith("const "):
                    self.assertNotIn("Packed", line, f"Non-const Packed*Array in {gd_path}: {line}")


if __name__ == "__main__":
    unittest.main()
