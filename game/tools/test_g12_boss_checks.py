"""Automated verification checks for Stage 8 — Giant Monster Boss Fight (G12b).

Run with:
    python3 -m unittest game/tools/test_g12_boss_checks.py -v
"""

from __future__ import annotations

import pathlib
import re
import struct
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
GAME_DIR = REPO_ROOT / "game"

POD_DIR = GAME_DIR / "minigames" / "pod_platformer"
BOSS_DIR = POD_DIR / "arena_boss"

RULES_GD = BOSS_DIR / "arena_boss_rules.gd"
STAGE_GD = BOSS_DIR / "arena_boss_stage.gd"
GAME_GD = BOSS_DIR / "arena_boss.gd"
GAME_TSCN = BOSS_DIR / "arena_boss.tscn"
DEMO_GD = BOSS_DIR / "arena_boss_demo.gd"
INFO_TRES = BOSS_DIR / "info.tres"
ART_MD = POD_DIR / "ART.md"

POD_RULES_GD = POD_DIR / "shared" / "pod_platformer_rules.gd"
POD_RIG_GD = POD_DIR / "shared" / "pod_rig.gd"
REGISTRY_GD = GAME_DIR / "autoload" / "minigame_registry.gd"
SHELL_GD = GAME_DIR / "core" / "minigame_shell.gd"
GEN_SCRIPT = GAME_DIR / "tools" / "generate_arena_boss_placeholders.py"
TEST_GD = GAME_DIR / "tools" / "test_arena_boss_g12.gd"

from game.tools.test_g5_checks import calculate_round_points, normalize_placements


def parse_gd_float(src: str, name: str) -> float:
    m = re.search(rf"(?:var|const)\s+{re.escape(name)}\s*:\s*float\s*=\s*(-?[0-9]+(?:\.[0-9]+)?)", src)
    if not m:
        raise AssertionError(f"Could not find float '{name}' in GDScript source")
    return float(m.group(1))


def parse_gd_int(src: str, name: str) -> int:
    m = re.search(rf"(?:var|const)\s+{re.escape(name)}\s*:\s*int\s*=\s*(-?[0-9]+)", src)
    if not m:
        raise AssertionError(f"Could not find int '{name}' in GDScript source")
    return int(m.group(1))


def read_png_size(path: pathlib.Path) -> tuple[int, int]:
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise AssertionError(f"Invalid PNG signature in {path}")
    w, h = struct.unpack(">II", data[16:24])
    return w, h


class TestG12BossPlaceholdersAndArtChecklist(unittest.TestCase):
    def test_placeholder_art_exists_with_expected_dimensions(self) -> None:
        expected_pngs = {
            GAME_DIR / "art" / "background" / "boss_arena_bg.png": (1920, 1080),
            GAME_DIR / "art" / "objects" / "boss_monster_idle.png": (640, 420),
            GAME_DIR / "art" / "objects" / "boss_monster_attack.png": (640, 420),
            GAME_DIR / "art" / "objects" / "boss_monster_roar.png": (640, 420),
            GAME_DIR / "art" / "objects" / "boss_monster_stunned.png": (640, 420),
            GAME_DIR / "art" / "objects" / "boss_monster_peaceful.png": (512, 512),
            GAME_DIR / "art" / "objects" / "boss_qi_node.png": (192, 192),
            GAME_DIR / "art" / "objects" / "boss_qi_node_armored.png": (192, 192),
            GAME_DIR / "art" / "objects" / "boss_qi_node_cracked.png": (192, 192),
            GAME_DIR / "art" / "objects" / "boss_qi_node_break.png": (192, 192),
            GAME_DIR / "art" / "objects" / "boss_qi_wave_h.png": (512, 170),
            GAME_DIR / "art" / "objects" / "boss_qi_wave_v.png": (240, 512),
            GAME_DIR / "art" / "objects" / "boss_minion_01.png": (192, 192),
            GAME_DIR / "art" / "objects" / "boss_minion_02.png": (192, 192),
            GAME_DIR / "art" / "objects" / "boss_golden_lotus.png": (192, 192),
            GAME_DIR / "art" / "objects" / "boss_purifying_pill.png": (256, 256),
            GAME_DIR / "art" / "ui" / "pod_arena_boss_title_card.png": (800, 600),
            GAME_DIR / "art" / "ui" / "pod_arena_boss_icon.png": (400, 300),
        }
        for path, dims in expected_pngs.items():
            self.assertTrue(path.is_file(), f"Missing Stage 8 placeholder PNG: {path}")
            self.assertEqual(read_png_size(path), dims, f"Unexpected dimensions for {path}")

        art_md = ART_MD.read_text(encoding="utf-8")
        for path in expected_pngs:
            rel = str(path.relative_to(REPO_ROOT)).replace("\\", "/")
            self.assertIn(rel, art_md, f"ART.md missing entry for {rel}")


class TestG12BossRulesAndMechanics(unittest.TestCase):
    def setUp(self) -> None:
        self.rules_src = RULES_GD.read_text(encoding="utf-8")
        self.pod_src = POD_RULES_GD.read_text(encoding="utf-8")
        self.rig_src = POD_RIG_GD.read_text(encoding="utf-8")
        self.stage_src = STAGE_GD.read_text(encoding="utf-8")
        self.game_src = GAME_GD.read_text(encoding="utf-8")

    def test_locked_in_boss_constants(self) -> None:
        self.assertEqual(parse_gd_int(self.rules_src, "GRID_COLS"), 3)
        self.assertEqual(parse_gd_int(self.rules_src, "GRID_ROWS"), 3)
        self.assertEqual(parse_gd_int(self.rules_src, "POD_MAX_HEARTS"), 3)
        self.assertAlmostEqual(parse_gd_float(self.rules_src, "TELEGRAPH_SEC"), 2.0, places=3)
        wave_hit = parse_gd_float(self.rules_src, "WAVE_HITBOX_SEC")
        wave_vis = parse_gd_float(self.rules_src, "WAVE_ACTIVE_SEC")
        self.assertGreater(wave_hit, 0.0)
        self.assertLessEqual(wave_hit, 0.15)
        self.assertLess(wave_hit, wave_vis)
        self.assertAlmostEqual(parse_gd_float(self.rules_src, "LOTUS_COOLDOWN_SEC"), 30.0, places=3)
        self.assertAlmostEqual(parse_gd_float(self.rules_src, "LOTUS_LIFETIME_SEC"), 5.0, places=3)
        self.assertAlmostEqual(parse_gd_float(self.rules_src, "PILL_CAP_PHASE_1"), 0.80, places=3)
        self.assertAlmostEqual(parse_gd_float(self.rules_src, "PILL_CAP_PHASE_2"), 0.95, places=3)
        self.assertAlmostEqual(parse_gd_float(self.rules_src, "PILL_CAP_PHASE_3"), 1.00, places=3)
        self.assertEqual(parse_gd_int(self.rules_src, "MAX_PHASES"), 3)
        self.assertEqual(parse_gd_int(self.rules_src, "ATTACKS_BEFORE_QI_NODES"), 3)

    def test_3x3_grid_navigability_and_escape_margins(self) -> None:
        grid_left = parse_gd_float(self.rules_src, "GRID_LEFT_X")
        grid_right = parse_gd_float(self.rules_src, "GRID_RIGHT_X")
        grid_top = parse_gd_float(self.rules_src, "GRID_TOP_Y")
        tier1_y = parse_gd_float(self.rules_src, "TIER1_PLATFORM_Y")
        tier0_y = parse_gd_float(self.rules_src, "TIER0_PLATFORM_Y")
        ground_y = parse_gd_float(self.pod_src, "GROUND_Y")
        gravity = parse_gd_float(self.pod_src, "GRAVITY")
        jump_vel = parse_gd_float(self.pod_src, "JUMP_VELOCITY")
        move_speed = parse_gd_float(self.pod_src, "MOVE_SPEED")
        col_margin = parse_gd_float(self.rules_src, "COL_HIT_MARGIN_X")
        telegraph = parse_gd_float(self.rules_src, "TELEGRAPH_SEC")

        # Wide, spacious stage filling >90% of the 1920px screen width
        self.assertGreaterEqual(grid_right - grid_left, 1750.0)
        self.assertLessEqual(grid_top, 450.0)

        col_w = (grid_right - grid_left) / 3.0
        max_jump_h = (jump_vel * jump_vel) / (2.0 * gravity)

        self.assertLessEqual(ground_y - tier1_y, max_jump_h - 20.0, "Ground -> bottom tier must clear cleanly")
        self.assertLessEqual(tier1_y - tier0_y, max_jump_h - 20.0, "Bottom tier -> top tier must clear cleanly")
        # Staggered 3 bottom-tier + 2 top-tier platforms in between
        self.assertIn("for gap_idx: int in [1, 2]:", self.rules_src)
        # Escape from any column center to adjacent safe column within the 1.5s telegraph
        center_escape_dist = (col_w * 0.5 - col_margin)
        self.assertLessEqual(
            center_escape_dist / move_speed,
            telegraph,
            f"Column-center escape ({center_escape_dist:.1f}px) must finish within {telegraph}s telegraph",
        )

    def test_ghost_music_bubbles_have_no_words(self) -> None:
        m = re.search(r"const GHOST_NOTE_SYMBOLS\s*:\s*Array\[String\]\s*=\s*\[([^\]]+)\]", self.rig_src)
        self.assertIsNotNone(m, "PodRig must define GHOST_NOTE_SYMBOLS")
        symbols = re.findall(r'"([^"]+)"', m.group(1))
        self.assertGreaterEqual(len(symbols), 3)
        for sym in symbols:
            self.assertFalse(re.search(r"[A-Za-z0-9]", sym), f"Ghost bubble '{sym}' must contain only music notes, no words")
        self.assertIn("signal ghost_note_pressed", self.rig_src)
        self.assertIn("_draw_ghost_overlay", self.rig_src)
        self.assertIn("revive_from_ghost", self.rig_src)

    def test_pill_clash_and_no_final_banner(self) -> None:
        # Attempt 1 & 2 clash banners allowed; Attempt 3 must NOT flash a banner!
        self.assertIn("if clash_phase < ArenaBossRules.MAX_PHASES:", self.game_src)
        self.assertIn("_spawn_music_note_projectile", self.stage_src)
        self.assertIn("TEX_BOSS_PEACEFUL", self.stage_src)
        self.assertIn("minion_count_for_pods", self.rules_src)
        self.assertIn("return maxi(1, pod_count / 2)", self.rules_src)
        self.assertIn("DOUBLE_ROW", self.rules_src)
        self.assertNotIn("DOUBLE_COL", self.rules_src, "Boss escalation uses Double Row only, never Double Column")
        self.assertIn("PodPlatformerRules.segment_intersects_circle(", self.stage_src)
        self.assertIn("phase_nodes_spawned and qi_nodes.is_empty()", self.stage_src)
        self.assertIn("if hz.is_lethal():", self.stage_src)
        self.assertIn("phase_attacks_triggered >= ArenaBossRules.ATTACKS_BEFORE_QI_NODES", self.stage_src)
        self.assertNotIn("segment_hits_circle", self.stage_src)
        # Verify pushback happens before player note presses in _step_pill_clash so 100% triggers victory cleanly
        clash_m = re.search(r"func _step_pill_clash\(.*?\nfunc ", self.stage_src, re.S)
        self.assertIsNotNone(clash_m)
        clash_body = clash_m.group(0)
        self.assertLess(
            clash_body.index("pill_pushback_rate"),
            clash_body.index("pill_progress + push_step"),
            "Boss pushback must apply before note presses so hitting 100% triggers Victory on Attempt 3",
        )

    def test_mvp_team_scoring_ranks_correctly(self) -> None:
        raw = {
            0: 2, 1: 2, 2: 2, 3: 2,
            4: 1, 5: 1, 6: 1, 7: 1,
            8: 2, 9: 2, 10: 2, 11: 2,
        }
        norm = normalize_placements(raw)
        pts = calculate_round_points(raw, [12, 13])
        self.assertEqual(norm[4], 1)
        self.assertEqual(norm[0], 5)
        self.assertEqual(norm[8], 5)
        self.assertGreater(pts[4], pts[0])
        self.assertEqual(pts[0], pts[8])
        self.assertEqual(pts[12], 0)


class TestG12BossFilesAndWiringIntegrity(unittest.TestCase):
    def test_required_files_and_wiring(self) -> None:
        for path in [
            RULES_GD,
            STAGE_GD,
            GAME_GD,
            GAME_TSCN,
            DEMO_GD,
            INFO_TRES,
            ART_MD,
            GEN_SCRIPT,
            TEST_GD,
        ]:
            self.assertTrue(path.is_file(), f"Missing required Stage 8 file: {path}")

        reg_src = REGISTRY_GD.read_text(encoding="utf-8")
        self.assertIn("res://minigames/pod_platformer/arena_boss/info.tres", reg_src)

        shell_src = SHELL_GD.read_text(encoding="utf-8")
        self.assertIn("ArenaBossDemo", shell_src)
        self.assertIn("_uses_arena_boss_demo", shell_src)

        info_src = INFO_TRES.read_text(encoding="utf-8")
        self.assertIn('id = "pod_arena_boss"', info_src)
        self.assertIn("needs_full_pods = true", info_src)
        self.assertIn("min_pods = 2", info_src)
        self.assertIn("allows_host_player = false", info_src)


if __name__ == "__main__":
    unittest.main()
