"""Automated verification checks for Milestone G4 (Join Screen + HostCursor + Hat assets).

Run with:
    python3 -m unittest game/tools/test_g4_checks.py -v
"""

from __future__ import annotations

import pathlib
import random
import re
import unittest
import xml.etree.ElementTree as ET

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
PLAYERS_GD = REPO_ROOT / "game" / "autoload" / "players.gd"
GAME_MANAGER_GD = REPO_ROOT / "game" / "autoload" / "game_manager.gd"
BOOT_GD = REPO_ROOT / "game" / "scenes" / "boot" / "boot.gd"
HOST_CURSOR_GD = REPO_ROOT / "game" / "core" / "ui" / "host_cursor.gd"
JOIN_SCREEN_GD = REPO_ROOT / "game" / "scenes" / "join" / "join_screen.gd"
JOIN_SCREEN_TSCN = REPO_ROOT / "game" / "scenes" / "join" / "join_screen.tscn"
TEST_JOIN_G4_GD = REPO_ROOT / "game" / "tools" / "test_join_g4.gd"
HATS_DIR = REPO_ROOT / "game" / "art" / "hats"

from game.tools.test_g3_checks import SimulatedPlayers, parse_ids_from_const_array


def compute_visible_pods(bridge_active: bool, seen_udp_pods: list[int], active_player_pods: list[int]) -> list[int]:
    """Mirrors JoinScreen.compute_visible_pods."""
    if bridge_active and seen_udp_pods:
        merged = {p for p in seen_udp_pods if 1 <= p <= 8} | {p for p in active_player_pods if 1 <= p <= 8}
        return sorted(merged)
    return list(range(1, 9))


def resolve_drop_action(carried: dict, target: dict) -> dict:
    """Mirrors JoinScreen.resolve_drop_action."""
    if not carried or not target:
        return {"action": "none"}
    ck = carried.get("kind", "")
    tk = target.get("kind", "")
    if ck == "player":
        pid = carried.get("pid", -1)
        pod_id = carried.get("pod_id", 0)
        if tk == "color":
            return {"action": "set_color", "pid": pid, "color_id": target.get("color_id", "")}
        if tk == "hat":
            return {"action": "set_pod_hat", "pod_id": pod_id, "hat_id": target.get("hat_id", "")}
        if tk == "player":
            other_pid = target.get("pid", -1)
            other_pod = target.get("pod_id", 0)
            if other_pid == pid:
                return {"action": "cancel"}
            if other_pod == pod_id and other_pid >= 0:
                return {"action": "swap_player_colors", "pid_a": pid, "pid_b": other_pid}
            return {"action": "none"}
        if tk == "pod_hat":
            other_pod = target.get("pod_id", 0)
            if other_pod == pod_id:
                return {"action": "cancel"}
            if other_pod >= 1:
                return {"action": "swap_pod_hats", "pod_a": pod_id, "pod_b": other_pod}
            return {"action": "none"}
    elif ck == "color":
        cid = carried.get("color_id", "")
        if tk == "color" and target.get("color_id", "") == cid:
            return {"action": "cancel"}
        if tk == "player":
            return {"action": "set_color", "pid": target.get("pid", -1), "color_id": cid}
    elif ck == "hat":
        hid = carried.get("hat_id", "")
        if tk == "hat" and target.get("hat_id", "") == hid:
            return {"action": "cancel"}
        if tk in ("player", "pod_hat"):
            return {"action": "set_pod_hat", "pod_id": target.get("pod_id", 0), "hat_id": hid}
    elif ck == "pod_hat":
        pod_a = carried.get("pod_id", 0)
        if tk == "pod_hat":
            pod_b = target.get("pod_id", 0)
            if pod_b == pod_a:
                return {"action": "cancel"}
            if pod_b >= 1:
                return {"action": "swap_pod_hats", "pod_a": pod_a, "pod_b": pod_b}
        if tk == "hat":
            return {"action": "set_pod_hat", "pod_id": pod_a, "hat_id": target.get("hat_id", "")}
        if tk == "player":
            pod_b = target.get("pod_id", 0)
            if pod_b == pod_a:
                return {"action": "cancel"}
            if pod_b >= 1:
                return {"action": "swap_pod_hats", "pod_a": pod_a, "pod_b": pod_b}
    return {"action": "none"}


class TestG4JoinScreen(unittest.TestCase):
    def setUp(self) -> None:
        self.players_src = PLAYERS_GD.read_text(encoding="utf-8")
        self.colors = parse_ids_from_const_array(self.players_src, "COLOR_PALETTE")
        self.hats = parse_ids_from_const_array(self.players_src, "HAT_CATALOG")

    def test_all_hat_svgs_exist_and_have_valid_svg_viewbox(self) -> None:
        valid_viewboxes = {"0 0 256 256", "0 0 512 512"}
        self.assertGreaterEqual(len(self.hats), 10)
        for hat_id in self.hats:
            svg_path = HATS_DIR / f"hat_{hat_id}.svg"
            self.assertTrue(svg_path.is_file(), f"Missing hat SVG: {svg_path}")
            root = ET.fromstring(svg_path.read_text(encoding="utf-8"))
            self.assertTrue(root.tag.endswith("svg"), f"Invalid SVG root in {svg_path}")
            self.assertIn(
                root.attrib.get("viewBox"),
                valid_viewboxes,
                f"Unexpected viewBox in {svg_path} (expected 0 0 256 256 or 0 0 512 512)",
            )

    def test_hat_512_alignment_and_cropping_helpers_present(self) -> None:
        char_src = (REPO_ROOT / "game" / "core" / "character.gd").read_text(encoding="utf-8")
        self.assertIn("static func hat_offset_for_texture", char_src)
        self.assertIn("144.0 / 512.0", char_src)
        for sym in (
            "func get_hat_icon_texture",
            "static func crop_hat_texture",
            "static func get_hat_head_anchor",
            "static func get_hat_head_draw_rect",
            "static func fit_texture_rect",
        ):
            self.assertIn(sym, self.players_src, f"Players missing {sym}")

    def test_visible_pods_follows_hardware_plus_activity(self) -> None:
        # Dev keyboard mode (no bridge) -> all 8 pods (32 spots)
        self.assertEqual(compute_visible_pods(False, [], []), [1, 2, 3, 4, 5, 6, 7, 8])
        # Bridge reporting 5 pods -> 5 pods (20 spots)
        self.assertEqual(compute_visible_pods(True, [1, 2, 3, 4, 5], []), [1, 2, 3, 4, 5])
        # Bridge reporting 5 pods + keyboard/bot player in Pod 7 -> union
        self.assertEqual(compute_visible_pods(True, [1, 2, 3, 4, 5], [7]), [1, 2, 3, 4, 5, 7])
        # Bridge reporting 8 pods -> 8 pods (32 spots)
        self.assertEqual(compute_visible_pods(True, list(range(1, 9)), []), [1, 2, 3, 4, 5, 6, 7, 8])

    def test_all_four_pick_up_and_drop_directions(self) -> None:
        p0 = {"kind": "player", "pid": 0, "pod_id": 1}
        p1 = {"kind": "player", "pid": 1, "pod_id": 1}
        p4 = {"kind": "player", "pid": 4, "pod_id": 2}
        col = {"kind": "color", "color_id": "teal"}
        hat = {"kind": "hat", "hat_id": "wizard"}
        pod1_hat = {"kind": "pod_hat", "pod_id": 1, "hat_id": "party"}
        pod2_hat = {"kind": "pod_hat", "pod_id": 2, "hat_id": "grapes"}

        # 1. Character -> Color swatch
        self.assertEqual(resolve_drop_action(p0, col), {"action": "set_color", "pid": 0, "color_id": "teal"})
        # 2. Color swatch -> Character
        self.assertEqual(resolve_drop_action(col, p0), {"action": "set_color", "pid": 0, "color_id": "teal"})
        # 3. Character -> Hat
        self.assertEqual(resolve_drop_action(p0, hat), {"action": "set_pod_hat", "pod_id": 1, "hat_id": "wizard"})
        # 4a. Hat -> Character
        self.assertEqual(resolve_drop_action(hat, p4), {"action": "set_pod_hat", "pod_id": 2, "hat_id": "wizard"})
        # 4b. Hat -> Pod hat icon
        self.assertEqual(resolve_drop_action(hat, pod2_hat), {"action": "set_pod_hat", "pod_id": 2, "hat_id": "wizard"})

        # Bonus direct swaps & cancel
        self.assertEqual(resolve_drop_action(pod1_hat, pod2_hat), {"action": "swap_pod_hats", "pod_a": 1, "pod_b": 2})
        self.assertEqual(resolve_drop_action(p0, p1), {"action": "swap_player_colors", "pid_a": 0, "pid_b": 1})
        self.assertEqual(resolve_drop_action(p0, p0), {"action": "cancel"})
        self.assertEqual(resolve_drop_action(col, hat), {"action": "none"})

    def test_g4_done_when_full_party_join_and_edit_flow(self) -> None:
        """Simulates the exact G4 Done-when checklist:
        Join 8 players across 3 pods (1 full, 2 partial), verify full-pod indicator,
        recolor a player, swap two pod-mates' colors, swap two pods' hats, start party.
        """
        sim = SimulatedPlayers(self.colors, self.hats, random.Random(2027))

        # Cannot start with 0 players
        self.assertEqual(len(sim.players), 0)

        # Join 8 players: Pod 1 full (slots 0..3), Pod 2 partial (4, 5), Pod 3 partial (8, 9)
        for slot in (0, 1, 2, 3, 4, 5, 8, 9):
            sim.on_slot_pressed(slot)

        self.assertEqual(len(sim.players), 8)
        self.assertTrue(sim.is_pod_full(1))
        self.assertFalse(sim.is_pod_full(2))
        self.assertFalse(sim.is_pod_full(3))
        self.assertEqual(sum(1 for p in sim.players.values() if p["pod_id"] == 2), 2)
        self.assertEqual(sum(1 for p in sim.players.values() if p["pod_id"] == 3), 2)

        # Recolor player 0 via Color -> Player direction to an unused color in Pod 1
        used_p1 = {sim.players[s]["color_id"] for s in range(4)}
        fresh = next(c for c in self.colors if c not in used_p1)
        act = resolve_drop_action({"kind": "color", "color_id": fresh}, {"kind": "player", "pid": 0, "pod_id": 1})
        self.assertEqual(act["action"], "set_color")
        self.assertEqual(sim.set_player_color(act["pid"], act["color_id"]), -1)
        self.assertEqual(sim.players[0]["color_id"], fresh)

        # Swap two pod-mates' colors via Player -> Color direction (giving slot 0 slot 1's color)
        c0 = sim.players[0]["color_id"]
        c1 = sim.players[1]["color_id"]
        act2 = resolve_drop_action({"kind": "player", "pid": 0, "pod_id": 1}, {"kind": "color", "color_id": c1})
        self.assertEqual(act2["action"], "set_color")
        self.assertEqual(sim.set_player_color(act2["pid"], act2["color_id"]), 1)
        self.assertEqual((sim.players[0]["color_id"], sim.players[1]["color_id"]), (c1, c0))

        # Swap two pods' hats via Hat -> Pod Hat Icon direction (giving Pod 1 Pod 3's hat)
        h1 = sim.pod_hats[1]
        h3 = sim.pod_hats[3]
        act3 = resolve_drop_action({"kind": "hat", "hat_id": h3}, {"kind": "pod_hat", "pod_id": 1, "hat_id": h1})
        self.assertEqual(act3["action"], "set_pod_hat")
        self.assertEqual(sim.set_pod_hat(act3["pod_id"], act3["hat_id"]), 3)
        self.assertEqual((sim.pod_hats[1], sim.pod_hats[3]), (h3, h1))
        self.assertEqual({sim.players[s]["hat_id"] for s in range(4)}, {h3})
        self.assertEqual({sim.players[s]["hat_id"] for s in (8, 9)}, {h1})

        # Verify all 3e invariants remain intact
        self.assertEqual(len(set(sim.pod_hats.values())), len(sim.pod_hats))
        for pod_id in (1, 2, 3):
            mates = [p for p in sim.players.values() if p["pod_id"] == pod_id]
            self.assertEqual(len({m["color_id"] for m in mates}), len(mates))
            self.assertEqual({m["hat_id"] for m in mates}, {sim.pod_hats[pod_id]})

        # Can now start party (>= 1 joined)
        self.assertGreaterEqual(len(sim.players), 1)

    def test_gdscript_and_scene_files_wired_cleanly(self) -> None:
        for path in (JOIN_SCREEN_TSCN, JOIN_SCREEN_GD, HOST_CURSOR_GD, BOOT_GD, GAME_MANAGER_GD, TEST_JOIN_G4_GD):
            self.assertTrue(path.is_file(), f"Missing required G4 file: {path}")

        boot_src = BOOT_GD.read_text(encoding="utf-8")
        self.assertIn('res://scenes/join/join_screen.tscn', boot_src)

        tscn_src = JOIN_SCREEN_TSCN.read_text(encoding="utf-8")
        self.assertIn('res://scenes/join/join_screen.gd', tscn_src)

        cursor_src = HOST_CURSOR_GD.read_text(encoding="utf-8")
        self.assertIn("class_name HostCursor", cursor_src)
        for action in ("host_up", "host_down", "host_left", "host_right", "host_confirm", "host_back"):
            self.assertIn(f'&"{action}"', cursor_src)
        self.assertIn("confirm_released", cursor_src)
        self.assertIn("moved_while_held", cursor_src)

        join_src = JOIN_SCREEN_GD.read_text(encoding="utf-8")
        self.assertIn("class_name JoinScreen", join_src)
        self.assertIn("PRESS YOUR BUTTON TO JOIN!", join_src)
        self.assertIn("FULL POD", join_src)
        self.assertIn("Start Party", join_src)
        self.assertIn("Shuffle Colors", join_src)
        self.assertIn("Shuffle Hats", join_src)
        self.assertIn("Sfx.note_on", join_src)
        self.assertIn("Sfx.note_off", join_src)
        self.assertIn("_animate_color_swap", join_src)
        self.assertIn("_animate_hat_swap", join_src)
        self.assertIn("GameManager.start_party()", join_src)
        # Layout anchor must stay decoupled from pop/jump tweens so newly joined
        # 4th players cannot capture an unlaid-out (0, 0) / (1, 1) transform.
        self.assertIn("sw.char_anchor", join_src)
        self.assertIn("sw.panel.size", join_src)
        # Holding a player's button for 1 second triggers the dance animation
        self.assertIn("DANCE_HOLD_SEC", join_src)
        self.assertIn('&"dance"', join_src)
        # Picking up a player dangles a live flailing character from HostCursor
        self.assertIn("set_carry_character", cursor_src)
        self.assertIn('&"flail"', cursor_src)
        self.assertIn("set_anchors_and_offsets_preset", cursor_src)
        self.assertIn("_cursor.set_carry_character", join_src)

        # Verify flail SVGs, build_animations sequence, and blob_body.tres flail animation
        flail_dir = REPO_ROOT / "game" / "art" / "characters" / "blob" / "flail_animation"
        for idx in range(1, 8):
            self.assertTrue((flail_dir / f"blob_flail_{idx:02d}.svg").is_file(), f"Missing blob_flail_{idx:02d}.svg")
        build_anim_src = (REPO_ROOT / "game" / "tools" / "build_animations.gd").read_text(encoding="utf-8")
        self.assertIn("[1, 2, 3, 1, 2, 3, 4, 5, 6, 7, 5, 6, 7, 4]", build_anim_src)
        self.assertIn("ANIM_FRAME_DURATIONS", build_anim_src)
        body_tres = (REPO_ROOT / "game" / "art" / "characters" / "blob" / "blob_body.tres").read_text(encoding="utf-8")
        self.assertIn('"name": &"flail"', body_tres)
        self.assertEqual(body_tres.count('"duration": 0.55'), 2)
        # Untinted face overlay keeps flail eye outlines pure white
        self.assertTrue((flail_dir / "blob_flail_face.svg").is_file())
        face_tres = (REPO_ROOT / "game" / "art" / "characters" / "blob" / "blob_face.tres").read_text(encoding="utf-8")
        self.assertIn('"name": &"flail"', face_tres)
        char_tscn = (REPO_ROOT / "game" / "core" / "character.tscn").read_text(encoding="utf-8")
        self.assertIn('name="FaceSprite"', char_tscn)

        # Verify jump/peak/fall/land SVGs, SpriteFrames, untinted fall face, and JoinScreen cycle
        jump_dir = REPO_ROOT / "game" / "art" / "characters" / "blob" / "jump_animation"
        for fname in (
            "blob_jump_01.svg",
            "blob_jump_02.svg",
            "blob_peak_01.svg",
            "blob_fall_01.svg",
            "blob_fall_02.svg",
            "blob_land_01.svg",
            "blob_fall_face.svg",
        ):
            self.assertTrue((jump_dir / fname).is_file(), f"Missing {fname}")
        for anim in ("jump", "peak", "fall", "land"):
            self.assertIn(f'"name": &"{anim}"', body_tres)
            self.assertIn(f'&"{anim}"', join_src)
        self.assertIn('"name": &"fall"', face_tres)

        # Verify Sour Gummy default font is installed and wired in project.godot
        fonts_dir = REPO_ROOT / "game" / "art" / "fonts"
        self.assertTrue((fonts_dir / "SourGummy-Variable.ttf").is_file())
        self.assertTrue((fonts_dir / "OFL.txt").is_file())
        self.assertTrue((fonts_dir / "sour_gummy.tres").is_file())
        self.assertTrue((fonts_dir / "sour_gummy_bold.tres").is_file())
        proj_src = (REPO_ROOT / "game" / "project.godot").read_text(encoding="utf-8")
        self.assertIn('theme/custom_font="res://art/fonts/sour_gummy.tres"', proj_src)

        # Ensure no non-constant Packed*Array(...) calls inside const declarations
        for gd_path in (HOST_CURSOR_GD, JOIN_SCREEN_GD, GAME_MANAGER_GD, BOOT_GD, TEST_JOIN_G4_GD):
            src = gd_path.read_text(encoding="utf-8")
            for line in src.splitlines():
                if line.lstrip().startswith("const "):
                    self.assertIsNone(
                        re.search(r"Packed\w*Array", line),
                        f"Non-const Packed*Array in {gd_path}: {line}",
                    )


if __name__ == "__main__":
    unittest.main()
