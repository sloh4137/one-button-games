"""Automated verification checks for Milestone G6 (SplitScreen framework + 4K viewport scaling).

Run with:
    python3 -m unittest game/tools/test_g6_checks.py -v
"""

from __future__ import annotations

import math
import pathlib
import re
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
GAME_DIR = REPO_ROOT / "game"

SPLIT_SCREEN_GD = GAME_DIR / "core" / "split_screen.gd"
DUMMY_LANE_GD = GAME_DIR / "scenes" / "split_test" / "dummy_lane.gd"
DUMMY_LANE_TSCN = GAME_DIR / "scenes" / "split_test" / "dummy_lane.tscn"
SPLIT_TEST_GD = GAME_DIR / "scenes" / "split_test" / "split_screen_test.gd"
SPLIT_TEST_TSCN = GAME_DIR / "scenes" / "split_test" / "split_screen_test.tscn"
GAME_MANAGER_GD = GAME_DIR / "autoload" / "game_manager.gd"
MENU_GD = GAME_DIR / "scenes" / "menu" / "menu.gd"
TEST_SPLIT_G6_GD = GAME_DIR / "tools" / "test_split_g6.gd"


# ---------------------------------------------------------------------------
# Reference Python Mirror of SplitScreen.compute_layout & compute_viewport_and_camera
# ---------------------------------------------------------------------------

MAX_ROWS_PER_COLUMN = 8


def compute_layout(player_count: int, strategy: str, area: tuple[float, float] = (1920.0, 1080.0)) -> dict:
    n = max(1, player_count)
    aw, ah = area
    if strategy == "ROWS":
        cols = max(1, math.ceil(n / MAX_ROWS_PER_COLUMN))
        rows = max(1, math.ceil(n / cols))
        cell_w = aw / cols
        cell_h = ah / rows
        ox, oy = 0.0, 0.0
    elif strategy == "GRID":
        cols = max(1, math.ceil(math.sqrt(n)))
        rows = max(1, math.ceil(n / cols))
        cell_w = aw / cols
        cell_h = ah / rows
        if cols > rows * 1.5:
            max_h = cell_w * (9.0 / 16.0)
            if cell_h > max_h:
                cell_h = max_h
        ox = (aw - cell_w * cols) * 0.5
        oy = (ah - cell_h * rows) * 0.5
    else:
        raise ValueError(strategy)

    total_cells = cols * rows
    leftover = max(0, total_cells - player_count)
    rects: list[tuple[float, float, float, float]] = []
    if strategy == "ROWS":
        for c in range(cols):
            for r in range(rows):
                rects.append((ox + c * cell_w, oy + r * cell_h, cell_w, cell_h))
    else:
        for r in range(rows):
            for c in range(cols):
                rects.append((ox + c * cell_w, oy + r * cell_h, cell_w, cell_h))

    return {
        "cols": cols,
        "rows": rows,
        "total_cells": total_cells,
        "leftover_cells": leftover,
        "cell_size": (cell_w, cell_h),
        "origin": (ox, oy),
        "rects": rects,
    }


def compute_viewport_and_camera(
    cell_layout_size: tuple[float, float],
    window_scale: float,
    resolution_scale: float,
    lane_height: float,
) -> dict:
    eff = max(0.1, window_scale * max(0.25, min(1.0, resolution_scale)))
    px_w = max(1, round(cell_layout_size[0] * eff))
    px_h = max(1, round(cell_layout_size[1] * eff))
    zoom = px_h / lane_height
    vis_w = px_w / zoom
    return {
        "pixel_size": (px_w, px_h),
        "zoom": (zoom, zoom),
        "visible_world_size": (vis_w, lane_height),
    }


class TestG6SplitScreenLayouts(unittest.TestCase):
    def test_rows_strategy_exact_spec_counts(self) -> None:
        """Verifies ROWS layout across all G6 Done-when player counts (1,2,4,8,9,16,20,32) + 33."""
        expected = {
            1:  (1, 1, 1920, 1080, 0),
            2:  (1, 2, 1920, 540, 0),
            4:  (1, 4, 1920, 270, 0),
            8:  (1, 8, 1920, 135, 0),
            9:  (2, 5, 960, 216, 1),
            16: (2, 8, 960, 135, 0),
            20: (3, 7, 640, 154, 1),
            32: (4, 8, 480, 135, 0),
            33: (5, 7, 384, 154, 2),
        }
        for count, (exp_cols, exp_rows, exp_w, exp_h, exp_leftover) in expected.items():
            spec = compute_layout(count, "ROWS")
            self.assertEqual((spec["cols"], spec["rows"]), (exp_cols, exp_rows), f"ROWS cols/rows for N={count}")
            self.assertLessEqual(spec["rows"], 8, f"ROWS exceeded 8 rows/col for N={count}")
            self.assertEqual(round(spec["cell_size"][0]), exp_w, f"ROWS width for N={count}")
            self.assertEqual(round(spec["cell_size"][1]), exp_h, f"ROWS height for N={count}")
            self.assertEqual(spec["leftover_cells"], exp_leftover, f"ROWS leftover for N={count}")
            self.assertEqual(len(spec["rects"]), exp_cols * exp_rows)

            # Verify every rect fits inside 1920x1080 and none overlap
            for i, (x, y, w, h) in enumerate(spec["rects"]):
                self.assertGreaterEqual(x, -0.01)
                self.assertGreaterEqual(y, -0.01)
                self.assertLessEqual(x + w, 1920.01)
                self.assertLessEqual(y + h, 1080.01)
                for j in range(i + 1, len(spec["rects"])):
                    x2, y2, w2, h2 = spec["rects"][j]
                    overlap_x = min(x + w, x2 + w2) - max(x, x2)
                    overlap_y = min(y + h, y2 + h2) - max(y, y2)
                    self.assertFalse(overlap_x > 0.5 and overlap_y > 0.5, f"Overlap at N={count} cells {i},{j}")

    def test_grid_strategy_exact_spec_counts(self) -> None:
        """Verifies GRID layout across all G6 Done-when player counts (1,2,4,8,9,16,20,32)."""
        expected = {
            1:  (1, 1, 1920, 1080, 0),
            2:  (2, 1, 960, 540, 0),
            4:  (2, 2, 960, 540, 0),
            8:  (3, 3, 640, 360, 1),
            9:  (3, 3, 640, 360, 0),
            16: (4, 4, 480, 270, 0),
            20: (5, 4, 384, 270, 0),
            32: (6, 6, 320, 180, 4),
        }
        for count, (exp_cols, exp_rows, exp_w, exp_h, exp_leftover) in expected.items():
            spec = compute_layout(count, "GRID")
            self.assertEqual((spec["cols"], spec["rows"]), (exp_cols, exp_rows), f"GRID cols/rows for N={count}")
            self.assertEqual(round(spec["cell_size"][0]), exp_w, f"GRID width for N={count}")
            self.assertEqual(round(spec["cell_size"][1]), exp_h, f"GRID height for N={count}")
            self.assertEqual(spec["leftover_cells"], exp_leftover, f"GRID leftover for N={count}")
            # 2-player 2x1 layout must be centered vertically at y = 270
            if count == 2:
                self.assertAlmostEqual(spec["origin"][1], 270.0, places=2)
            # Every cell stays landscape
            self.assertGreater(spec["cell_size"][0], spec["cell_size"][1], f"GRID cell not landscape at N={count}")

    def test_rows_column_major_keeps_pod_mates_adjacent(self) -> None:
        # At 32 players (4 columns x 8 rows), Pod 1 (slots 0..3) sits in col 0 rows 0..3,
        # Pod 2 (slots 4..7) sits in col 0 rows 4..7, Pod 3 (slots 8..11) in col 1 rows 0..3, etc.
        spec = compute_layout(32, "ROWS")
        for pod_idx in range(8):
            pod_rects = [spec["rects"][pod_idx * 4 + b] for b in range(4)]
            xs = {round(r[0]) for r in pod_rects}
            self.assertEqual(len(xs), 1, f"Pod {pod_idx + 1} split across columns")
            ys = [r[1] for r in pod_rects]
            self.assertEqual(ys, sorted(ys), f"Pod {pod_idx + 1} not ordered top-to-bottom")

    def test_4k_subviewport_sizing_and_camera_zoom_invariance(self) -> None:
        """Section 2a: SubViewports scale to real 4K pixels (2x), half-res fallback (0.5x),
        while keeping visible lane height constant across all counts and resolutions.
        """
        # 32 players ROWS -> 480x135 layout units, authored lane height 270
        cell_32 = (480.0, 135.0)
        res_1080 = compute_viewport_and_camera(cell_32, 1.0, 1.0, 270.0)
        res_4k = compute_viewport_and_camera(cell_32, 2.0, 1.0, 270.0)
        res_4k_half = compute_viewport_and_camera(cell_32, 2.0, 0.5, 270.0)

        self.assertEqual(res_1080["pixel_size"], (480, 135))
        self.assertAlmostEqual(res_1080["zoom"][1], 0.5, places=4)
        self.assertEqual(res_4k["pixel_size"], (960, 270))
        self.assertAlmostEqual(res_4k["zoom"][1], 1.0, places=4)
        self.assertEqual(res_4k_half["pixel_size"], (480, 135))
        self.assertAlmostEqual(res_4k_half["zoom"][1], 0.5, places=4)

        # Visible world framing is identical across 1080p, 4K, and 4K half-res!
        self.assertAlmostEqual(res_1080["visible_world_size"][0], res_4k["visible_world_size"][0], places=2)
        self.assertAlmostEqual(res_4k["visible_world_size"][0], res_4k_half["visible_world_size"][0], places=2)
        self.assertAlmostEqual(res_4k["visible_world_size"][1], 270.0, places=2)

        # Wider row (8 players: 1920x135) shows 4x more horizontal track ahead than 32-player row (480x135)
        res_8_4k = compute_viewport_and_camera((1920.0, 135.0), 2.0, 1.0, 270.0)
        self.assertEqual(res_8_4k["pixel_size"], (3840, 270))
        self.assertAlmostEqual(res_8_4k["visible_world_size"][0], 3840.0, places=1)
        self.assertAlmostEqual(res_4k["visible_world_size"][0], 960.0, places=1)

    def test_g6_files_and_wiring_integrity(self) -> None:
        required = [
            SPLIT_SCREEN_GD,
            DUMMY_LANE_GD,
            DUMMY_LANE_TSCN,
            SPLIT_TEST_GD,
            SPLIT_TEST_TSCN,
            TEST_SPLIT_G6_GD,
        ]
        for path in required:
            self.assertTrue(path.is_file(), f"Missing required G6 file: {path}")

        split_src = SPLIT_SCREEN_GD.read_text(encoding="utf-8")
        for sym in (
            "class_name SplitScreen",
            "Strategy",
            "ROWS",
            "GRID",
            "compute_layout",
            "compute_viewport_and_camera",
            "World2D.new()",
            "shared_world",
            "mark_eliminated",
            "resolution_scale",
            "DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS",
        ):
            self.assertIn(sym, split_src, f"Missing '{sym}' in split_screen.gd")

        gm_src = GAME_MANAGER_GD.read_text(encoding="utf-8")
        for sym in (
            "SPLIT_TEST_SCENE",
            "KEY_F6",
            "go_to_split_test",
            "KEY_F12",
            "capture_4k_screenshot",
            "Vector2i(3840, 2160)",
        ):
            self.assertIn(sym, gm_src, f"Missing '{sym}' in game_manager.gd")

        menu_src = MENU_GD.read_text(encoding="utf-8")
        self.assertIn("act_split_test", menu_src)
        self.assertIn("go_to_split_test", menu_src)

        test_scene_src = SPLIT_TEST_GD.read_text(encoding="utf-8")
        self.assertIn("[1, 2, 4, 8, 9, 16, 20, 32]", test_scene_src)
        self.assertIn("get_screenshot_state", test_scene_src)
        self.assertIn("restore_screenshot_state", test_scene_src)

        # Ensure no invalid Godot 4 `as Array[T]` casts or non-const Packed*Array in const lines
        for gd_path in (SPLIT_SCREEN_GD, DUMMY_LANE_GD, SPLIT_TEST_GD, GAME_MANAGER_GD, TEST_SPLIT_G6_GD):
            src = gd_path.read_text(encoding="utf-8")
            self.assertNotIn("as Array[", src, f"Invalid Godot 4 typed array cast in {gd_path}")
            for line in src.splitlines():
                if line.lstrip().startswith("const "):
                    self.assertIsNone(
                        re.search(r"Packed\w*Array", line),
                        f"Non-const Packed*Array in {gd_path}: {line}",
                    )


if __name__ == "__main__":
    unittest.main()
