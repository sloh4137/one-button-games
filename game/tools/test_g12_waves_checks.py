"""Automated verification checks for Stage 7 — Pill-Refining Platform Waves (G12a).

Run with:
    python3 -m unittest game/tools/test_g12_waves_checks.py -v
"""

from __future__ import annotations

import pathlib
import re
import struct
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
GAME_DIR = REPO_ROOT / "game"

POD_DIR = GAME_DIR / "minigames" / "pod_platformer"
WAVES_DIR = POD_DIR / "arena_waves"

RULES_GD = WAVES_DIR / "arena_waves_rules.gd"
STAGE_GD = WAVES_DIR / "arena_waves_stage.gd"
GAME_GD = WAVES_DIR / "arena_waves.gd"
GAME_TSCN = WAVES_DIR / "arena_waves.tscn"
DEMO_GD = WAVES_DIR / "arena_waves_demo.gd"
INFO_TRES = WAVES_DIR / "info.tres"
ART_MD = POD_DIR / "ART.md"

POD_RULES_GD = POD_DIR / "shared" / "pod_platformer_rules.gd"
REGISTRY_GD = GAME_DIR / "autoload" / "minigame_registry.gd"
SHELL_GD = GAME_DIR / "core" / "minigame_shell.gd"
GEN_SCRIPT = GAME_DIR / "tools" / "generate_arena_waves_placeholders.py"
TEST_GD = GAME_DIR / "tools" / "test_arena_waves_g12.gd"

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


def parse_rect2_list_from_func(src: str, func_name: str) -> list[tuple[float, float, float, float]]:
    m = re.search(rf"static func {re.escape(func_name)}\(\)[^:]*:\s*return\s*\[(.*?)\]", src, re.S)
    if not m:
        raise AssertionError(f"Could not locate {func_name}() in GDScript source")
    body = m.group(1).replace("CENTER_DAIS_Y", "616.0")
    rects = re.findall(
        r"Rect2\(\s*(-?[0-9.]+)\s*,\s*(-?[0-9.]+)\s*,\s*(-?[0-9.]+)\s*,\s*(-?[0-9.]+)\s*\)",
        body,
    )
    return [(float(x), float(y), float(w), float(h)) for x, y, w, h in rects]


def read_png_size(path: pathlib.Path) -> tuple[int, int]:
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise AssertionError(f"Invalid PNG signature in {path}")
    w, h = struct.unpack(">II", data[16:24])
    return w, h


class TestG12WavesPlaceholdersAndArtChecklist(unittest.TestCase):
    def test_placeholder_art_exists_with_expected_dimensions(self) -> None:
        expected_pngs = {
            GAME_DIR / "art" / "background" / "waves_arena_bg.png": (1920, 1080),
            GAME_DIR / "art" / "objects" / "waves_instructor_refine.png": (256, 256),
            GAME_DIR / "art" / "objects" / "waves_cauldron.png": (256, 256),
            GAME_DIR / "art" / "objects" / "waves_herb_01.png": (128, 128),
            GAME_DIR / "art" / "objects" / "waves_herb_02.png": (128, 128),
            GAME_DIR / "art" / "objects" / "waves_herb_03.png": (128, 128),
            GAME_DIR / "art" / "objects" / "waves_herb_04.png": (128, 128),
            GAME_DIR / "art" / "objects" / "waves_portal_01.png": (256, 256),
            GAME_DIR / "art" / "objects" / "waves_portal_02.png": (256, 256),
            GAME_DIR / "art" / "objects" / "waves_portal_03.png": (256, 256),
            GAME_DIR / "art" / "objects" / "waves_enemy_ground_01.png": (256, 256),
            GAME_DIR / "art" / "objects" / "waves_enemy_ground_02.png": (256, 256),
            GAME_DIR / "art" / "objects" / "waves_enemy_flying_01.png": (256, 256),
            GAME_DIR / "art" / "objects" / "waves_enemy_flying_02.png": (256, 256),
            GAME_DIR / "art" / "objects" / "waves_enemy_defeat.png": (256, 256),
            GAME_DIR / "art" / "objects" / "waves_pill_success_01.png": (384, 384),
            GAME_DIR / "art" / "objects" / "waves_pill_success_02.png": (384, 384),
            GAME_DIR / "art" / "objects" / "waves_pill_success_03.png": (384, 384),
            GAME_DIR / "art" / "objects" / "waves_heart_full.png": (128, 128),
            GAME_DIR / "art" / "objects" / "waves_heart_empty.png": (128, 128),
            GAME_DIR / "art" / "ui" / "pod_arena_waves_title_card.png": (800, 600),
            GAME_DIR / "art" / "ui" / "pod_arena_waves_icon.png": (400, 300),
        }
        for path, dims in expected_pngs.items():
            self.assertTrue(path.is_file(), f"Missing Stage 7 placeholder PNG: {path}")
            self.assertEqual(read_png_size(path), dims, f"Unexpected dimensions for {path}")

        art_md = ART_MD.read_text(encoding="utf-8")
        for path in expected_pngs:
            rel = str(path.relative_to(REPO_ROOT)).replace("\\", "/")
            self.assertIn(rel, art_md, f"ART.md missing entry for {rel}")

        gen_src = GEN_SCRIPT.read_text(encoding="utf-8")
        self.assertIn("if force or not path.exists():", gen_src)


class TestG12WavesRulesPathsAndBalance(unittest.TestCase):
    def setUp(self) -> None:
        self.src = RULES_GD.read_text(encoding="utf-8")
        self.pod_src = POD_RULES_GD.read_text(encoding="utf-8")
        self.platforms = parse_rect2_list_from_func(self.src, "get_platforms")

    def test_locked_in_constants_and_enemy_balance(self) -> None:
        self.assertAlmostEqual(parse_gd_float(self.src, "DEFAULT_SPAWN_DURATION_SEC"), 120.0, places=3)
        self.assertAlmostEqual(parse_gd_float(self.src, "PORTAL_TELEGRAPH_SEC"), 1.0, places=3)
        self.assertEqual(parse_gd_int(self.src, "SPAWN_POINT_COUNT"), 12)
        self.assertEqual(parse_gd_int(self.src, "HERB_COUNT"), 12)
        self.assertEqual(parse_gd_int(self.src, "INSTRUCTOR_MAX_HEARTS"), 3)

        g_spd = parse_gd_float(self.src, "GROUND_ENEMY_SPEED")
        f_spd = parse_gd_float(self.src, "FLYING_ENEMY_SPEED")
        f_ratio = parse_gd_float(self.src, "FLYING_SPAWN_RATIO")
        self.assertGreater(f_spd, g_spd * 1.4, "Flying enemies must be noticeably faster than ground jumpers")
        self.assertLess(f_ratio, 0.40, "Flying enemies must spawn less often than ground enemies")
        self.assertGreater(f_ratio, 0.15)
        self.assertAlmostEqual(parse_gd_float(self.src, "SPAWN_COUNT_SCALE"), 0.90, places=3)

        rig_src = (POD_DIR / "shared" / "pod_rig.gd").read_text(encoding="utf-8")
        m_hat = re.search(r"var\s+hat_sz\s*:\s*float\s*=\s*([0-9.]+)", rig_src)
        self.assertIsNotNone(m_hat)
        self.assertGreaterEqual(float(m_hat.group(1)), 72.0, "Lion head hat should be large and easy to distinguish")

    def test_12_side_spawn_points_and_navigable_platforms(self) -> None:
        # Verify 12 spawn points (6 left defined via _make_spawn + 6 right mirrored via _mirror_spawn)
        left_spawns = re.findall(r"specs\.append\(_make_spawn\((\d+),\s*(-?\d+),\s*EnemyKind\.(\w+)", self.src)
        right_spawns = re.findall(r"specs\.append\(_mirror_spawn\((\d+),", self.src)
        self.assertEqual(len(left_spawns) + len(right_spawns), 12)
        ground_left = sum(1 for _, _, kind in left_spawns if kind == "GROUND")
        flying_left = sum(1 for _, _, kind in left_spawns if kind == "FLYING")
        self.assertEqual(ground_left, 4, "4 left + 4 right = 8 ground spawn points")
        self.assertEqual(flying_left, 2, "2 left + 2 right = 4 flying spawn points")

        # Verify flat ground segments stay strictly grounded (arc_height == 0.0),
        # platform transitions jump (arc_height > 0.0), flying spawns sit in the 4 corners,
        # AND no ground or flying monster path ever passes through the interior of any platform!
        for m in re.finditer(r"_make_spawn\((\d+),\s*-1,\s*EnemyKind\.(\w+),\s*Vector2\(([0-9.]+),\s*([0-9.]+)\),\s*\[(.*?)\]\)", self.src, re.S):
            spawn_idx = int(m.group(1))
            kind = m.group(2)
            portal_x = float(m.group(3))
            portal_y = float(m.group(4))
            if kind == "FLYING":
                self.assertLessEqual(portal_x, 110.0, f"Flying spawn {spawn_idx} must be in left corner")
                self.assertTrue(
                    portal_y <= 180.0 or portal_y >= 920.0,
                    f"Flying spawn {spawn_idx} y={portal_y} must be in top or bottom corner",
                )
            wps = [
                (float(x), float(y), float(a))
                for x, y, a in re.findall(
                    r'Vector2\(\s*([0-9.]+)\s*,\s*([0-9.]+)\s*\),\s*"arc_height"\s*:\s*([0-9.]+)',
                    m.group(5),
                )
            ]
            self.assertGreaterEqual(len(wps), 4)
            for (x0, y0, _a0), (x1, y1, a1) in zip(wps, wps[1:]):
                if kind == "GROUND":
                    if y0 == y1:
                        self.assertEqual(a1, 0.0, f"Spawn {spawn_idx} flat segment must stay grounded")
                    else:
                        self.assertGreater(a1, 0.0, f"Spawn {spawn_idx} platform transition should jump")

                # Sample interior of every segment and confirm feet/body never pass through a platform solid box
                for step in range(1, 40):
                    u = step / 40.0
                    px = x0 + (x1 - x0) * u
                    py = y0 + (y1 - y0) * u
                    if kind == "GROUND" and a1 > 0.0:
                        py -= 4.0 * a1 * u * (1.0 - u)
                    for rx, ry, rw, rh in self.platforms:
                        if kind == "GROUND":
                            # Feet point (px, py) must never penetrate inside platform interior (ry+2 .. ry+rh)
                            inside = (rx < px < rx + rw) and (ry + 2.0 < py < ry + rh + 12.0)
                        else:
                            # Flying enemy center must stay clear of every platform box
                            inside = (rx - 12.0 < px < rx + rw + 12.0) and (ry - 18.0 < py < ry + rh + 18.0)
                        self.assertFalse(
                            inside,
                            f"Spawn {spawn_idx} ({kind}) passes through platform {(rx, ry, rw, rh)} at ({px:.1f}, {py:.1f})",
                        )

        # Verify every adjacent platform tier gap is navigable by our pod jump
        gravity = parse_gd_float(self.pod_src, "GRAVITY")
        jump_vel = parse_gd_float(self.pod_src, "JUMP_VELOCITY")
        ground_y = parse_gd_float(self.pod_src, "GROUND_Y")
        max_jump_h = (jump_vel * jump_vel) / (2.0 * gravity)

        tier_ys = sorted({py for _px, py, _pw, _ph in self.platforms} | {ground_y}, reverse=True)
        for lower_y, upper_y in zip(tier_ys, tier_ys[1:]):
            gap = lower_y - upper_y
            self.assertLessEqual(gap, max_jump_h - 40.0, f"Stage 7 tier gap {gap}px exceeds pod jump {max_jump_h:.1f}px")

    def test_team_kill_scoring_ranks_highest_kills_first(self) -> None:
        # 3 full pods: Pod 2 (14 kills) > Pod 1 (9 kills) == Pod 3 (9 kills)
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


class TestG12WavesFilesAndWiringIntegrity(unittest.TestCase):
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
            self.assertTrue(path.is_file(), f"Missing required Stage 7 file: {path}")

        reg_src = REGISTRY_GD.read_text(encoding="utf-8")
        self.assertIn("res://minigames/pod_platformer/arena_waves/info.tres", reg_src)

        shell_src = SHELL_GD.read_text(encoding="utf-8")
        self.assertIn("ArenaWavesDemo", shell_src)
        self.assertIn("_uses_arena_waves_demo", shell_src)
        self.assertIn("_is_defeat_restart_required", shell_src)
        self.assertIn("_build_defeat_banner", shell_src)
        self.assertIn("Restart Round", shell_src)

        res_src = (GAME_DIR / "core" / "minigame_results.gd").read_text(encoding="utf-8")
        self.assertIn("var award_points: bool = true", res_src)
        self.assertIn("var require_restart: bool = false", res_src)

        info_src = INFO_TRES.read_text(encoding="utf-8")
        self.assertIn('id = "pod_arena_waves"', info_src)
        self.assertIn("needs_full_pods = true", info_src)
        self.assertIn("min_pods = 2", info_src)
        self.assertIn("allows_host_player = false", info_src)
        self.assertIn("round_seconds = 120.0", info_src)

        stage_src = STAGE_GD.read_text(encoding="utf-8")
        self.assertIn("start_pill_success_animation", stage_src)
        self.assertIn("start_defeat_animation", stage_src)
        self.assertIn("instructor_hearts", stage_src)
        self.assertIn("waves_heart_full.png", stage_src)
        self.assertIn("waves_heart_empty.png", stage_src)
        self.assertIn("spawning_finished and portals.is_empty() and monsters.is_empty()", stage_src)
        for tex in [
            "waves_arena_bg.png",
            "waves_instructor_refine.png",
            "waves_cauldron.png",
            "waves_herb_01.png",
            "waves_herb_04.png",
            "waves_portal_01.png",
            "waves_portal_03.png",
            "waves_enemy_ground_01.png",
            "waves_enemy_ground_02.png",
            "waves_enemy_flying_01.png",
            "waves_enemy_flying_02.png",
            "waves_enemy_defeat.png",
            "waves_pill_success_01.png",
            "waves_pill_success_03.png",
        ]:
            self.assertIn(tex, stage_src, f"ArenaWavesStage missing texture preload for {tex}")


if __name__ == "__main__":
    unittest.main()
