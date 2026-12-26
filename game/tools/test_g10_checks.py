"""Automated verification checks for Milestone G10 (Flappy Sword Flying).

Run with:
    python3 -m unittest game/tools/test_g10_checks.py -v
"""

from __future__ import annotations

import math
import pathlib
import random
import re
import struct
import unittest
import zlib

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
GAME_DIR = REPO_ROOT / "game"

FLAPPY_DIR = GAME_DIR / "minigames" / "flappy_sword"
RULES_GD = FLAPPY_DIR / "flappy_rules.gd"
BOT_GD = FLAPPY_DIR / "flappy_bot.gd"
STAGE_GD = FLAPPY_DIR / "flappy_sword_stage.gd"
GAME_GD = FLAPPY_DIR / "flappy_sword.gd"
GAME_TSCN = FLAPPY_DIR / "flappy_sword.tscn"
DEMO_GD = FLAPPY_DIR / "flappy_sword_demo.gd"
INFO_TRES = FLAPPY_DIR / "info.tres"
ART_MD = FLAPPY_DIR / "ART.md"

REGISTRY_GD = GAME_DIR / "autoload" / "minigame_registry.gd"
SHELL_GD = GAME_DIR / "core" / "minigame_shell.gd"
RESULTS_GD = GAME_DIR / "core" / "minigame_results.gd"
SFX_GD = GAME_DIR / "autoload" / "sfx.gd"
GEN_SCRIPT = GAME_DIR / "tools" / "generate_flappy_sword_placeholders.py"
TEST_GD = GAME_DIR / "tools" / "test_flappy_sword_g10.gd"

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


def png_has_translucent_pixels(path: pathlib.Path) -> bool:
    """Checks that an RGBA PNG contains semi-transparent pixels (0 < alpha < 255)."""
    data = path.read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    pos = 8
    w = h = color_type = 0
    idat_chunks: list[bytes] = []
    while pos < len(data):
        length = struct.unpack(">I", data[pos : pos + 4])[0]
        ctype = data[pos + 4 : pos + 8]
        chunk = data[pos + 8 : pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            w, h, _bit_depth, color_type = struct.unpack(">IIBB", chunk[:10])
        elif ctype == b"IDAT":
            idat_chunks.append(chunk)
        elif ctype == b"IEND":
            break
    assert color_type == 6, f"Expected RGBA PNG (color_type 6), got {color_type}"
    raw = zlib.decompress(b"".join(idat_chunks))
    stride = 1 + w * 4
    # Sample center band where the translucent Lion Dance box is drawn
    for y in range(h // 3, (2 * h) // 3, 4):
        row_start = y * stride + 1
        for x in range(w // 3, (2 * w) // 3, 4):
            alpha = raw[row_start + x * 4 + 3]
            if 0 < alpha < 255:
                return True
    return False


# ---------------------------------------------------------------------------
# Reference Python Mirror of FlappyRules
# ---------------------------------------------------------------------------

def step_jetpack_y(
    y_norm: float,
    vy_norm: float,
    is_held: bool,
    delta: float,
    gravity: float,
    thrust: float,
    max_rise: float,
    max_fall: float,
    min_y: float,
    max_y: float,
) -> tuple[float, float]:
    accel = gravity - (thrust if is_held else 0.0)
    next_vy = max(max_rise, min(max_fall, vy_norm + accel * delta))
    next_y = y_norm + next_vy * delta
    if next_y < min_y:
        next_y = min_y
        if next_vy < 0.0:
            next_vy = 0.0
    elif next_y > max_y:
        next_y = max_y
        if next_vy > 0.0:
            next_vy = 0.0
    return next_y, next_vy


def check_wall_collision(
    player_x: float,
    y_norm: float,
    wall_screen_x: float,
    wall_width: float,
    gap_center_norm: float,
    gap_height_norm: float,
    hit_half_w: float,
    hit_r_norm: float,
) -> bool:
    half_w = wall_width * 0.5
    if player_x + hit_half_w <= wall_screen_x - half_w:
        return False
    if player_x - hit_half_w >= wall_screen_x + half_w:
        return False
    gap_top = max(0.04, min(0.92, gap_center_norm - gap_height_norm * 0.5))
    gap_bot = max(0.08, min(0.96, gap_center_norm + gap_height_norm * 0.5))
    return (y_norm - hit_r_norm) < gap_top or (y_norm + hit_r_norm) > gap_bot


def compute_pod_column_xs(k: int, left_x: float, right_x: float) -> list[float]:
    k = max(1, k)
    if k == 1:
        return [260.0]
    if k == 2:
        return [185.0, 385.0]
    if k == 3:
        return [150.0, 325.0, 500.0]
    step = (right_x - left_x) / float(k - 1)
    return [left_x + i * step for i in range(k)]


def build_flappy_placements(
    active_pids: list[int],
    stats: dict[int, dict],
    finish_world_x: float,
) -> tuple[dict[int, int], bool, int]:
    entries = []
    finishers = 0
    for pid in active_pids:
        st = stats.get(pid, {})
        finished = bool(st.get("finished", False))
        dist = float(st.get("course_distance", 0.0))
        if finished:
            finishers += 1
        sort_dist = round(finish_world_x) if finished else round(max(0.0, dist))
        entries.append({"pid": pid, "finished": finished, "sort_dist": sort_dist})

    entries.sort(key=lambda e: (not e["finished"], -e["sort_dist"], e["pid"]))
    raw: dict[int, int] = {}
    rank = 1
    for i, e in enumerate(entries):
        if i > 0:
            prev = entries[i - 1]
            if not (e["finished"] == prev["finished"] and e["sort_dist"] == prev["sort_dist"]):
                rank = i + 1
        raw[e["pid"]] = rank
    return raw, (finishers > 0), finishers


class TestG10PlaceholdersAndArtChecklist(unittest.TestCase):
    def test_placeholder_art_exists_with_expected_dimensions_and_translucency(self) -> None:
        expected_pngs = {
            GAME_DIR / "art" / "background" / "flappy_sword_sky_bg.png": (1920, 1080),
            GAME_DIR / "art" / "background" / "flappy_sword_top_scenery.png": (1920, 320),
            GAME_DIR / "art" / "objects" / "flappy_sword_sword.png": (256, 96),
            GAME_DIR / "art" / "objects" / "flappy_sword_wall_normal.png": (256, 640),
            GAME_DIR / "art" / "objects" / "flappy_sword_wall_qi.png": (256, 640),
            GAME_DIR / "art" / "objects" / "flappy_sword_qi_stream.png": (256, 256),
            GAME_DIR / "art" / "objects" / "flappy_sword_monster_peek.png": (512, 320),
            GAME_DIR / "art" / "objects" / "flappy_sword_monster_idle.png": (512, 320),
            GAME_DIR / "art" / "objects" / "flappy_sword_monster_roar.png": (512, 320),
            GAME_DIR / "art" / "objects" / "flappy_sword_lion_cache.png": (512, 320),
            GAME_DIR / "art" / "ui" / "flappy_sword_title_card.png": (800, 600),
            GAME_DIR / "art" / "ui" / "flappy_sword_icon.png": (400, 300),
        }
        for path, dims in expected_pngs.items():
            self.assertTrue(path.is_file(), f"Missing placeholder PNG: {path}")
            self.assertEqual(read_png_size(path), dims, f"Unexpected dimensions for {path}")

        # Lion Dance Cache placeholder must be slightly transparent (0 < alpha < 255)
        lion_path = GAME_DIR / "art" / "objects" / "flappy_sword_lion_cache.png"
        self.assertTrue(
            png_has_translucent_pixels(lion_path),
            "Lion dance vehicle cache placeholder must include translucent pixels",
        )

        self.assertTrue(ART_MD.is_file(), "Missing game/minigames/flappy_sword/ART.md")
        art_md = ART_MD.read_text(encoding="utf-8")
        for path in expected_pngs:
            rel = str(path.relative_to(REPO_ROOT)).replace("\\", "/")
            self.assertIn(rel, art_md, f"ART.md missing entry for {rel}")

        gen_src = GEN_SCRIPT.read_text(encoding="utf-8")
        self.assertIn("if force or not path.exists():", gen_src)


class TestG10RulesFairnessAndSimulation(unittest.TestCase):
    def setUp(self) -> None:
        self.src = RULES_GD.read_text(encoding="utf-8")
        self.gravity = parse_gd_float(self.src, "GRAVITY_NORM")
        self.thrust = parse_gd_float(self.src, "THRUST_ACCEL_NORM")
        self.max_rise = parse_gd_float(self.src, "MAX_RISE_SPEED_NORM")
        self.max_fall = parse_gd_float(self.src, "MAX_FALL_SPEED_NORM")
        self.min_y = parse_gd_float(self.src, "MIN_Y_NORM")
        self.max_y = parse_gd_float(self.src, "MAX_Y_NORM")
        self.hit_r = parse_gd_float(self.src, "PLAYER_HIT_RADIUS_NORM")
        self.hit_hw = parse_gd_float(self.src, "PLAYER_HIT_HALF_W")
        self.left_x = parse_gd_float(self.src, "POD_ZONE_LEFT_X")
        self.right_x = parse_gd_float(self.src, "POD_ZONE_RIGHT_X")
        self.micro_stagger = parse_gd_float(self.src, "SEAT_MICRO_STAGGER_X")
        self.act1_walls = parse_gd_int(self.src, "ACT1_WALL_COUNT")
        self.act2_walls = parse_gd_int(self.src, "ACT2_WALL_COUNT")
        self.act1_speed = parse_gd_float(self.src, "ACT1_SPEED")
        self.act2_speed = parse_gd_float(self.src, "ACT2_SPEED")
        self.gap_min = parse_gd_float(self.src, "GAP_MIN_NORM")
        self.clearing_len = parse_gd_float(self.src, "FINISH_CLEARING_LEN")
        self.cache_offset = parse_gd_float(self.src, "CACHE_OFFSET_BEYOND_FINISH")

    def test_progressive_gap_scaling_and_finish_clearing(self) -> None:
        self.assertAlmostEqual(self.gap_min, 0.40, places=3)
        self.assertIn("const GAP_MAX_NORM: float = GAP_MIN_NORM * 2.0", self.src)
        self.assertGreaterEqual(self.clearing_len, 2000.0, "Must provide a wall-free clearing before finish")
        self.assertGreaterEqual(self.cache_offset, 500.0, "Vehicle cache sits further right when players finish")

    def test_spoiler_free_preview_and_hud_and_sword_flying_anim(self) -> None:
        info_src = INFO_TRES.read_text(encoding="utf-8")
        for spoiler in ("monster", "beast", "purple Qi", "Lion", "Act 1", "Act 2"):
            self.assertNotIn(spoiler.lower(), info_src.lower(), f"Preview info.tres should not spoil '{spoiler}'")

        demo_src = DEMO_GD.read_text(encoding="utf-8")
        for forbidden in ("TEX_MONSTER", "TEX_WALL_QI", "TEX_LION_CACHE", "Monster", "Lion"):
            self.assertNotIn(forbidden, demo_src, f"Live preview should not contain '{forbidden}'")
        self.assertIn('&"sword_flying"', demo_src)
        self.assertNotIn('&"fall"', demo_src)

        stage_src = STAGE_GD.read_text(encoding="utf-8")
        self.assertNotIn("ACT 1", stage_src)
        self.assertNotIn("ACT 2", stage_src)
        self.assertIn('&"sword_flying"', stage_src)
        self.assertNotIn('&"fall"', stage_src)

    def test_2_tier_column_spacing_and_front_row_lookahead(self) -> None:
        # 4 pods in a 1880-wide tier with 4 seats per pod -> 16 players per tier, 32 total
        col_xs = compute_pod_column_xs(4, self.left_x, self.right_x)
        all_xs = []
        for cx in col_xs:
            for s in range(4):
                all_xs.append(cx + (s - 1.5) * self.micro_stagger)
        # Every player in the tier has a strictly unique X coordinate
        self.assertEqual(len(set(round(x, 2) for x in all_xs)), 16)
        # Front-most player still gets >= 1,300 px (>= 3.1s even at Act 2 speed!) of open lookahead
        tier_width = 1880.0
        lookahead = tier_width - max(all_xs)
        self.assertGreaterEqual(lookahead, 1300.0)
        self.assertGreaterEqual(lookahead / self.act2_speed, 3.0)

    def test_jetpack_hold_physics_and_wall_collision(self) -> None:
        self.assertGreater(self.thrust, self.gravity, "Thrust must overcome gravity to rise")
        y, vy = 0.55, 0.0
        for _ in range(20):
            y, vy = step_jetpack_y(
                y, vy, True, 1.0 / 60.0,
                self.gravity, self.thrust, self.max_rise, self.max_fall, self.min_y, self.max_y,
            )
        self.assertLess(y, 0.48)
        self.assertLess(vy, 0.0)

        y2, vy2 = 0.45, 0.0
        for _ in range(20):
            y2, vy2 = step_jetpack_y(
                y2, vy2, False, 1.0 / 60.0,
                self.gravity, self.thrust, self.max_rise, self.max_fall, self.min_y, self.max_y,
            )
        self.assertGreater(y2, 0.52)
        self.assertGreater(vy2, 0.0)

        # Center gap clear, upper/lower wall hit
        self.assertFalse(check_wall_collision(300.0, 0.50, 300.0, 76.0, 0.50, 0.34, self.hit_hw, self.hit_r))
        self.assertTrue(check_wall_collision(300.0, 0.18, 300.0, 76.0, 0.50, 0.34, self.hit_hw, self.hit_r))
        self.assertTrue(check_wall_collision(300.0, 0.84, 300.0, 76.0, 0.50, 0.34, self.hit_hw, self.hit_r))

    def test_course_distance_fairness_and_story_gate(self) -> None:
        # Front player (x=540) and back player (x=120) both crash into Wall #5 at world_x=3760 ->
        # their course_distance (scroll_x + player_x) is identical (~3722), so they TIE even though
        # the back player crashed ~1.2s later in wall-clock time!
        finish_x = 12500.0
        stats = {
            0: {"finished": True, "course_distance": finish_x},
            1: {"finished": True, "course_distance": finish_x},
            2: {"finished": False, "course_distance": 3722.2},
            3: {"finished": False, "course_distance": 3721.8},
        }
        raw, cleared, fin_cnt = build_flappy_placements([0, 1, 2, 3], stats, finish_x)
        self.assertTrue(cleared)
        self.assertEqual(fin_cnt, 2)
        norm = normalize_placements(raw)
        pts = calculate_round_points(raw)
        self.assertEqual(norm, {0: 1, 1: 1, 2: 3, 3: 3})
        # Finishers split 1st+2nd (ceil((7+4)/2) = 6); tied 3rd split 3rd+4th (ceil((2+1)/2) = 2)
        self.assertEqual(pts, {0: 6, 1: 6, 2: 2, 3: 2})

        # Wipeout -> stage_cleared is False (blocks Story Mode progression until someone finishes)
        wipe_stats = {
            0: {"finished": False, "course_distance": 2600.0},
            1: {"finished": False, "course_distance": 5200.0},
        }
        raw_w, cleared_w, fin_w = build_flappy_placements([0, 1], wipe_stats, finish_x)
        self.assertFalse(cleared_w)
        self.assertEqual(fin_w, 0)
        self.assertEqual(normalize_placements(raw_w), {1: 1, 0: 2})

        # Full 32-player Mario Kart scoreboard sanity check
        rng = random.Random(1010)
        pids_32 = list(range(32))
        stats_32 = {}
        for pid in pids_32:
            if pid < 5:
                stats_32[pid] = {"finished": True, "course_distance": finish_x}
            else:
                stats_32[pid] = {"finished": False, "course_distance": rng.uniform(1500.0, 11800.0)}
        raw_32, cleared_32, fin_32 = build_flappy_placements(pids_32, stats_32, finish_x)
        pts_32 = calculate_round_points(raw_32)
        self.assertTrue(cleared_32)
        self.assertEqual(fin_32, 5)
        self.assertEqual(len(pts_32), 32)
        self.assertTrue(all(v >= 1 for v in pts_32.values()))
        # All 5 finishers tie for 1st and receive identical top points
        self.assertEqual(len(set(pts_32[p] for p in range(5))), 1)
        self.assertGreater(pts_32[0], pts_32[5])


class TestG10FilesAndWiringIntegrity(unittest.TestCase):
    def test_required_files_and_wiring(self) -> None:
        required = [
            RULES_GD,
            BOT_GD,
            STAGE_GD,
            GAME_GD,
            GAME_TSCN,
            DEMO_GD,
            INFO_TRES,
            ART_MD,
            GEN_SCRIPT,
            TEST_GD,
        ]
        for path in required:
            self.assertTrue(path.is_file(), f"Missing required G10 file: {path}")

        reg_src = REGISTRY_GD.read_text(encoding="utf-8")
        self.assertIn("res://minigames/flappy_sword/info.tres", reg_src)

        shell_src = SHELL_GD.read_text(encoding="utf-8")
        self.assertIn("FlappySwordDemo", shell_src)
        self.assertIn("_uses_flappy_sword_demo", shell_src)

        res_src = RESULTS_GD.read_text(encoding="utf-8")
        self.assertIn("var stage_cleared: bool", res_src)
        self.assertIn("var finisher_count: int", res_src)

        sfx_src = SFX_GD.read_text(encoding="utf-8")
        self.assertIn("func play_monster_roar()", sfx_src)

        info_src = INFO_TRES.read_text(encoding="utf-8")
        self.assertIn('id = "flappy_sword"', info_src)
        self.assertIn("res://minigames/flappy_sword/flappy_sword.tscn", info_src)
        self.assertIn("res://art/ui/flappy_sword_icon.png", info_src)
        self.assertIn("res://art/ui/flappy_sword_title_card.png", info_src)

        # Verify stage uses all required placeholder art textures (zero missing assets)
        stage_src = STAGE_GD.read_text(encoding="utf-8")
        for tex in [
            "flappy_sword_sky_bg.png",
            "flappy_sword_top_scenery.png",
            "flappy_sword_sword.png",
            "flappy_sword_wall_normal.png",
            "flappy_sword_wall_qi.png",
            "flappy_sword_qi_stream.png",
            "flappy_sword_monster_peek.png",
            "flappy_sword_monster_idle.png",
            "flappy_sword_monster_roar.png",
            "flappy_sword_lion_cache.png",
        ]:
            self.assertIn(tex, stage_src, f"Stage missing texture preload for {tex}")


if __name__ == "__main__":
    unittest.main()
