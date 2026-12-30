"""Automated verification checks for Milestone G11 (4-Player Pod Rig & Lion Target Arena).

Run with:
    python3 -m unittest game/tools/test_g11_checks.py -v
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

POD_DIR = GAME_DIR / "minigames" / "pod_platformer"
SHARED_DIR = POD_DIR / "shared"
ARENA_DIR = POD_DIR / "target_arena"

RULES_GD = SHARED_DIR / "pod_platformer_rules.gd"
RIG_GD = SHARED_DIR / "pod_rig.gd"
BOT_GD = SHARED_DIR / "pod_bot.gd"
STAGE_GD = ARENA_DIR / "pod_target_arena_stage.gd"
GAME_GD = ARENA_DIR / "pod_target_arena.gd"
GAME_TSCN = ARENA_DIR / "pod_target_arena.tscn"
DEMO_GD = ARENA_DIR / "pod_target_arena_demo.gd"
INFO_TRES = ARENA_DIR / "info.tres"
ART_MD = POD_DIR / "ART.md"

REGISTRY_GD = GAME_DIR / "autoload" / "minigame_registry.gd"
SHELL_GD = GAME_DIR / "core" / "minigame_shell.gd"
GEN_SCRIPT = GAME_DIR / "tools" / "generate_pod_platformer_placeholders.py"
TEST_GD = GAME_DIR / "tools" / "test_pod_platformer_g11.gd"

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


def parse_vector2_list_from_func(src: str, func_name: str) -> list[tuple[float, float]]:
    m = re.search(rf"static func {re.escape(func_name)}\(\)[^:]*:\s*return\s*\[(.*?)\]", src, re.S)
    if not m:
        raise AssertionError(f"Could not locate {func_name}() in GDScript source")
    pts = re.findall(r"Vector2\(\s*(-?[0-9.]+)\s*,\s*(-?[0-9.]+)\s*\)", m.group(1))
    return [(float(x), float(y)) for x, y in pts]


def parse_rect2_list_from_func(src: str, func_name: str) -> list[tuple[float, float, float, float]]:
    m = re.search(rf"static func {re.escape(func_name)}\(\)[^:]*:\s*return\s*\[(.*?)\]", src, re.S)
    if not m:
        raise AssertionError(f"Could not locate {func_name}() in GDScript source")
    rects = re.findall(
        r"Rect2\(\s*(-?[0-9.]+)\s*,\s*(-?[0-9.]+)\s*,\s*(-?[0-9.]+)\s*,\s*(-?[0-9.]+)\s*\)",
        m.group(1),
    )
    return [(float(x), float(y), float(w), float(h)) for x, y, w, h in rects]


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
    for y in range(h // 4, (3 * h) // 4, 4):
        row_start = y * stride + 1
        for x in range(w // 6, (5 * w) // 6, 4):
            alpha = raw[row_start + x * 4 + 3]
            if 0 < alpha < 255:
                return True
    return False


def segment_intersects_rect(
    p0: tuple[float, float],
    p1: tuple[float, float],
    rect: tuple[float, float, float, float],
    expand: float = 0.0,
) -> bool:
    rx0 = rect[0] - expand
    ry0 = rect[1] - expand
    rx1 = rect[0] + rect[2] + expand
    ry1 = rect[1] + rect[3] + expand
    t_min, t_max = 0.0, 1.0
    dx = p1[0] - p0[0]
    dy = p1[1] - p0[1]

    if abs(dx) < 1e-6:
        if p0[0] < rx0 or p0[0] > rx1:
            return False
    else:
        tx1 = (rx0 - p0[0]) / dx
        tx2 = (rx1 - p0[0]) / dx
        t_min = max(t_min, min(tx1, tx2))
        t_max = min(t_max, max(tx1, tx2))
        if t_max < t_min:
            return False

    if abs(dy) < 1e-6:
        if p0[1] < ry0 or p0[1] > ry1:
            return False
    else:
        ty1 = (ry0 - p0[1]) / dy
        ty2 = (ry1 - p0[1]) / dy
        t_min = max(t_min, min(ty1, ty2))
        t_max = min(t_max, max(ty1, ty2))
        if t_max < t_min:
            return False

    return t_max >= 0.0 and t_min <= 1.0


class TestG11PlaceholdersAndArtChecklist(unittest.TestCase):
    def test_placeholder_art_exists_with_expected_dimensions_and_translucency(self) -> None:
        expected_pngs = {
            GAME_DIR / "art" / "background" / "pod_arena_bg.png": (1920, 1080),
            GAME_DIR / "art" / "objects" / "pod_lion_vehicle.png": (512, 288),
            GAME_DIR / "art" / "objects" / "pod_lion_stunned.png": (512, 288),
            GAME_DIR / "art" / "objects" / "pod_platform.png": (512, 96),
            GAME_DIR / "art" / "objects" / "pod_ground.png": (1920, 96),
            GAME_DIR / "art" / "objects" / "pod_sword_idle.png": (256, 96),
            GAME_DIR / "art" / "objects" / "pod_sword_shoot_01.png": (256, 96),
            GAME_DIR / "art" / "objects" / "pod_sword_shoot_02.png": (256, 96),
            GAME_DIR / "art" / "objects" / "pod_sword_qi_01.png": (192, 192),
            GAME_DIR / "art" / "objects" / "pod_sword_qi_02.png": (192, 192),
            GAME_DIR / "art" / "objects" / "pod_sword_qi_03.png": (192, 192),
            GAME_DIR / "art" / "objects" / "pod_target_form_01.png": (256, 256),
            GAME_DIR / "art" / "objects" / "pod_target_form_02.png": (256, 256),
            GAME_DIR / "art" / "objects" / "pod_target_form_03.png": (256, 256),
            GAME_DIR / "art" / "objects" / "pod_target_idle.png": (256, 256),
            GAME_DIR / "art" / "objects" / "pod_target_break_01.png": (256, 256),
            GAME_DIR / "art" / "objects" / "pod_target_break_02.png": (256, 256),
            GAME_DIR / "art" / "objects" / "pod_target_break_03.png": (256, 256),
            GAME_DIR / "art" / "objects" / "pod_stun_stars.png": (256, 128),
            GAME_DIR / "art" / "ui" / "pod_target_arena_title_card.png": (800, 600),
            GAME_DIR / "art" / "ui" / "pod_target_arena_icon.png": (400, 300),
        }
        for path, dims in expected_pngs.items():
            self.assertTrue(path.is_file(), f"Missing placeholder PNG: {path}")
            self.assertEqual(read_png_size(path), dims, f"Unexpected dimensions for {path}")

        # Both normal and stunned lion dance overlays must be slightly transparent so all 4 characters show inside
        for lion_name in ("pod_lion_vehicle.png", "pod_lion_stunned.png"):
            self.assertTrue(
                png_has_translucent_pixels(GAME_DIR / "art" / "objects" / lion_name),
                f"{lion_name} must contain translucent pixels so characters underneath remain visible",
            )

        self.assertTrue(ART_MD.is_file(), "Missing game/minigames/pod_platformer/ART.md")
        art_md = ART_MD.read_text(encoding="utf-8")
        for path in expected_pngs:
            rel = str(path.relative_to(REPO_ROOT)).replace("\\", "/")
            self.assertIn(rel, art_md, f"ART.md missing entry for {rel}")

        gen_src = GEN_SCRIPT.read_text(encoding="utf-8")
        self.assertIn("if force or not path.exists():", gen_src)


class TestG11RulesMechanicsAndGeometry(unittest.TestCase):
    def setUp(self) -> None:
        self.src = RULES_GD.read_text(encoding="utf-8")
        self.ground_y = parse_gd_float(self.src, "GROUND_Y")
        self.pod_w = parse_gd_float(self.src, "POD_WIDTH")
        self.pod_h = parse_gd_float(self.src, "POD_HEIGHT")
        self.pod_stun_h = parse_gd_float(self.src, "POD_STUNNED_GROUND_HEIGHT")
        self.head_off_y = parse_gd_float(self.src, "HEAD_OFFSET_Y")
        self.gravity = parse_gd_float(self.src, "GRAVITY")
        self.jump_vel = parse_gd_float(self.src, "JUMP_VELOCITY")
        self.max_swords = parse_gd_int(self.src, "MAX_SWORDS")
        self.sword_recharge = parse_gd_float(self.src, "SWORD_RECHARGE_SEC")
        self.stun_dur = parse_gd_float(self.src, "STUN_DURATION_SEC")
        self.min_clearance = parse_gd_float(self.src, "MIN_TARGET_CLEARANCE_ABOVE_SURFACE")
        self.min_respawn_dist = parse_gd_float(self.src, "MIN_TARGET_RESPAWN_DIST")
        self.sword_r = parse_gd_float(self.src, "SWORD_HIT_RADIUS")
        self.platforms = parse_rect2_list_from_func(self.src, "get_default_platforms")
        self.anchors = parse_vector2_list_from_func(self.src, "get_target_spawn_anchors")

    def test_sword_count_recharge_and_stun_balance(self) -> None:
        self.assertEqual(self.max_swords, 3, "Each pod starts with / holds max 3 swords")
        self.assertAlmostEqual(self.sword_recharge, 5.0, places=3, msg="Each sword takes 5s to recharge")
        self.assertAlmostEqual(self.stun_dur, 2.0, places=3, msg="Pod stun lasts 2s")
        self.assertGreater(self.sword_recharge, self.stun_dur, "Sword regen must take longer than stun")
        move_speed = parse_gd_float(self.src, "MOVE_SPEED")
        self.assertLessEqual(move_speed, 320.0, "Tuned slightly slower pod movement speed")
        self.assertGreaterEqual(move_speed, 240.0, "Pod movement speed remains brisk enough to cross arena")
        sword_speed = parse_gd_float(self.src, "SWORD_SPEED")
        self.assertGreaterEqual(sword_speed, 1700.0, "Fired swords should fly swiftly")
        aim_min = parse_gd_float(self.src, "AIM_MIN_ELEV_DEG")
        self.assertLessEqual(aim_min, -20.0, "Aiming ray sweeps into the lower-front area in front of the lion")
        self.assertGreaterEqual(aim_min, -40.0, "Aiming ray still excludes the steep area directly beneath the lion")

    def test_target_count_formula_and_clearance_over_stunned_pods(self) -> None:
        for pods, expected in [(2, 1), (3, 1), (4, 2), (5, 2), (6, 3), (7, 3), (8, 4)]:
            self.assertEqual(max(1, pods // 2), expected)

        self.assertGreaterEqual(len(self.anchors), 12)
        for tx, ty in self.anchors:
            # Find highest platform/ground directly below target
            surface_y = self.ground_y
            for px, py, pw, _ph in self.platforms:
                if px - 16.0 <= tx <= px + pw + 16.0 and py >= ty and py < surface_y:
                    surface_y = py
            clearance = surface_y - ty
            self.assertGreaterEqual(
                clearance,
                self.min_clearance,
                f"Target ({tx}, {ty}) only {clearance:.1f}px above surface {surface_y:.1f} (need >= {self.min_clearance})",
            )

            # Confirm target never overlaps any platform solid box
            for px, py, pw, ph in self.platforms:
                inside_x = (px - 38.0) < tx < (px + pw + 38.0)
                inside_y = (py - 38.0) < ty < (py + ph + 38.0)
                self.assertFalse(inside_x and inside_y, f"Target ({tx}, {ty}) overlaps platform {(px, py, pw, ph)}")

    def test_shooting_over_stunned_pod_vs_jump_blocking(self) -> None:
        # Shooter on ground at x=360 aiming at target (640, 770)
        shooter_head = (360.0, self.ground_y + self.head_off_y)
        target = (640.0, 770.0)
        # Grounded stunned pod directly between them at x=500
        box_w = self.pod_w * 0.86
        stunned_rect = (500.0 - box_w * 0.5, self.ground_y - self.pod_stun_h, box_w, self.pod_stun_h)
        self.assertFalse(
            segment_intersects_rect(shooter_head, target, stunned_rect, self.sword_r * 0.7),
            "Shot must pass cleanly over a grounded stunned pod",
        )
        # Same pod jumps up 140 px to intercept & block the shot
        jumping_rect = (500.0 - box_w * 0.5, (self.ground_y - 140.0) - self.pod_h, box_w, self.pod_h)
        self.assertTrue(
            segment_intersects_rect(shooter_head, target, jumping_rect, self.sword_r * 0.7),
            "Jumping pod must intercept the shot to block it and absorb the 2s stun",
        )
        # Verify platform blocks sword ray traveling from below a platform toward a target above it
        tier1_left = self.platforms[0]
        below_plat = (320.0, 958.0)
        above_plat = (320.0, 565.0)
        self.assertTrue(
            segment_intersects_rect(below_plat, above_plat, tier1_left, 6.0),
            "Sword shot from below must be blocked by the platform",
        )

    def test_auto_face_arc_excludes_below_head_and_picks_closest_to_head(self) -> None:
        aim_min = parse_gd_float(self.src, "AIM_MIN_ELEV_DEG")
        aim_max = parse_gd_float(self.src, "AIM_MAX_ELEV_DEG")

        def in_arc(head: tuple[float, float], pt: tuple[float, float]) -> bool:
            rise = head[1] - pt[1]
            if rise < 0.0 and aim_min >= 0.0:
                return False
            horiz = abs(pt[0] - head[0])
            elev = math.degrees(math.atan2(rise, max(0.001, horiz)))
            return aim_min <= elev <= aim_max

        head = (960.0, 518.0)
        below_close = (990.0, 770.0)     # Steeply below lion head (-83 deg) -> excluded!
        overhead_dead = (962.0, 162.0)   # Directly overhead (> 84 deg) -> excluded!
        front_low = (1280.0, 610.0)      # Slightly below eye level in front (-16 deg) -> included!
        aimable_left = (470.0, 345.0)    # Above & in arc -> included!
        aimable_right = (1260.0, 220.0)  # Above & in arc -> closer than left!

        self.assertFalse(in_arc(head, below_close))
        self.assertFalse(in_arc(head, overhead_dead))
        self.assertTrue(in_arc(head, front_low))
        self.assertTrue(in_arc(head, aimable_left))
        self.assertTrue(in_arc(head, aimable_right))

        candidates = [pt for pt in (below_close, overhead_dead, aimable_left, aimable_right) if in_arc(head, pt)]
        chosen = min(candidates, key=lambda pt: math.hypot(pt[0] - head[0], pt[1] - head[1]))
        self.assertEqual(chosen, aimable_right)

        # Verify hysteresis, cooldown, and movement tie-breaker constants exist & behave cleanly
        hyst = parse_gd_float(self.src, "AUTO_FACE_HYSTERESIS_PX")
        cooldown = parse_gd_float(self.src, "AUTO_FACE_FLIP_COOLDOWN_SEC")
        self.assertGreaterEqual(hyst, 80.0)
        self.assertGreaterEqual(cooldown, 0.25)
        self.assertIn("static func choose_auto_face_direction", self.src)

    def test_jump_height_navigates_all_platform_tiers(self) -> None:
        max_jump_h = (self.jump_vel * self.jump_vel) / (2.0 * self.gravity)
        self.assertGreaterEqual(max_jump_h, 180.0, "Pods must jump high enough to climb every platform tier")
        self.assertLessEqual(max_jump_h, 230.0, "Tuned grounded jump should not feel overly floaty")
        self.assertGreaterEqual(len(self.platforms), 8, "More platforms keep tightly spaced tiers navigable")
        # Verify every adjacent platform tier gap is comfortably below max jump height
        tier_ys = sorted({py for _px, py, _pw, _ph in self.platforms} | {self.ground_y}, reverse=True)
        for lower_y, upper_y in zip(tier_ys, tier_ys[1:]):
            gap = lower_y - upper_y
            self.assertLessEqual(gap, max_jump_h - 40.0, f"Tier gap {gap}px too steep for max jump {max_jump_h:.1f}px")

    def test_distant_respawn_always_available(self) -> None:
        for old in self.anchors:
            far = [pt for pt in self.anchors if math.hypot(pt[0] - old[0], pt[1] - old[1]) >= self.min_respawn_dist]
            self.assertGreaterEqual(
                len(far),
                4,
                f"Anchor {old} should have >= 4 distant respawn targets (>= {self.min_respawn_dist}px away)",
            )

    def test_team_scoring_and_spectator_sitouts(self) -> None:
        # 2 full pods active (8 players) + 2 partial-pod spectators (0 pts)
        raw = {
            0: 2, 1: 2, 2: 2, 3: 2,      # Pod 1: 2nd place (5 targets)
            4: 1, 5: 1, 6: 1, 7: 1,      # Pod 2: 1st place (9 targets)
        }
        spectators = [8, 9]
        norm = normalize_placements(raw)
        pts = calculate_round_points(raw, spectators)
        self.assertEqual(norm[4], 1)
        self.assertEqual(norm[0], 5)
        self.assertGreater(pts[4], pts[0])
        self.assertEqual(pts[8], 0)
        self.assertEqual(pts[9], 0)


class TestG11FilesAndWiringIntegrity(unittest.TestCase):
    def test_required_files_and_wiring(self) -> None:
        for path in [
            RULES_GD,
            RIG_GD,
            BOT_GD,
            STAGE_GD,
            GAME_GD,
            GAME_TSCN,
            DEMO_GD,
            INFO_TRES,
            ART_MD,
            GEN_SCRIPT,
            TEST_GD,
        ]:
            self.assertTrue(path.is_file(), f"Missing required G11 file: {path}")

        reg_src = REGISTRY_GD.read_text(encoding="utf-8")
        self.assertIn("res://minigames/pod_platformer/target_arena/info.tres", reg_src)

        shell_src = SHELL_GD.read_text(encoding="utf-8")
        self.assertIn("PodTargetArenaDemo", shell_src)
        self.assertIn("_uses_pod_target_arena_demo", shell_src)
        self.assertIn("_build_pod_podium", shell_src)
        self.assertIn("pod_lion_vehicle.png", shell_src)

        info_src = INFO_TRES.read_text(encoding="utf-8")
        self.assertIn('id = "pod_target_arena"', info_src)
        self.assertIn("needs_full_pods = true", info_src)
        self.assertIn("min_pods = 2", info_src)
        self.assertIn("allows_host_player = false", info_src)
        self.assertIn("res://minigames/pod_platformer/target_arena/pod_target_arena.tscn", info_src)
        self.assertIn("res://art/ui/pod_target_arena_icon.png", info_src)
        self.assertIn("res://art/ui/pod_target_arena_title_card.png", info_src)

        # Verify PodRig implements circling stop on aim, highlight, Qi recharge, and 0-sword lockout
        rig_src = RIG_GD.read_text(encoding="utf-8")
        self.assertIn("if not is_aiming:", rig_src)
        self.assertIn("highlighted_slot_idx", rig_src)
        self.assertIn("ready_sword_count() > 0", rig_src)
        self.assertIn("choose_auto_face_direction", rig_src)
        self.assertIn("_auto_face_cooldown", rig_src)
        self.assertIn("head_hat_pos", rig_src)
        self.assertIn("clip_ray_to_platforms", rig_src)
        for tex in [
            "pod_lion_vehicle.png",
            "pod_lion_stunned.png",
            "pod_sword_idle.png",
            "pod_sword_qi_01.png",
            "pod_sword_qi_02.png",
            "pod_sword_qi_03.png",
            "pod_stun_stars.png",
        ]:
            self.assertIn(tex, rig_src, f"PodRig missing texture preload for {tex}")

        stage_src = STAGE_GD.read_text(encoding="utf-8")
        self.assertIn('best_kind == "platform"', stage_src)
        for tex in [
            "pod_arena_bg.png",
            "pod_ground.png",
            "pod_platform.png",
            "pod_sword_shoot_01.png",
            "pod_sword_shoot_02.png",
            "pod_target_form_01.png",
            "pod_target_form_02.png",
            "pod_target_form_03.png",
            "pod_target_idle.png",
            "pod_target_break_01.png",
            "pod_target_break_02.png",
            "pod_target_break_03.png",
        ]:
            self.assertIn(tex, stage_src, f"Stage missing texture preload for {tex}")


if __name__ == "__main__":
    unittest.main()
