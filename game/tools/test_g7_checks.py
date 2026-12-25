"""Automated verification checks for Milestone G7 (Runner Rows + shared runner physics/course/bot + placeholders).

Run with:
    python3 -m unittest game/tools/test_g7_checks.py -v
"""

from __future__ import annotations

import math
import pathlib
import random
import re
import struct
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
GAME_DIR = REPO_ROOT / "game"

RUNNER_DIR = GAME_DIR / "minigames" / "runner"
RUNNER_BODY_GD = RUNNER_DIR / "shared" / "runner_body.gd"
COURSE_GD = RUNNER_DIR / "shared" / "course.gd"
RUNNER_BOT_GD = RUNNER_DIR / "shared" / "runner_bot.gd"
RUNNER_DEMO_GD = RUNNER_DIR / "shared" / "runner_demo.gd"
RUNNER_LANE_GD = RUNNER_DIR / "runner_rows" / "runner_lane.gd"
RUNNER_LANE_TSCN = RUNNER_DIR / "runner_rows" / "runner_lane.tscn"
RUNNER_ROWS_GD = RUNNER_DIR / "runner_rows" / "runner_rows.gd"
RUNNER_ROWS_TSCN = RUNNER_DIR / "runner_rows" / "runner_rows.tscn"
RUNNER_INFO_TRES = RUNNER_DIR / "runner_rows" / "info.tres"
RUNNER_ART_MD = RUNNER_DIR / "ART.md"
REGISTRY_GD = GAME_DIR / "autoload" / "minigame_registry.gd"
GAME_MANAGER_GD = GAME_DIR / "autoload" / "game_manager.gd"
BUTTON_HUB_GD = GAME_DIR / "autoload" / "button_hub.gd"
HOST_CURSOR_GD = GAME_DIR / "core" / "ui" / "host_cursor.gd"
MENU_GD = GAME_DIR / "scenes" / "menu" / "menu.gd"
SHELL_GD = GAME_DIR / "core" / "minigame_shell.gd"
PROJECT_GODOT = GAME_DIR / "project.godot"
TEST_RUNNER_G7_GD = GAME_DIR / "tools" / "test_runner_g7.gd"

from game.tools.test_g5_checks import calculate_round_points, normalize_placements


# ---------------------------------------------------------------------------
# Helpers to parse numeric constants directly from GDScript source
# ---------------------------------------------------------------------------

def parse_gd_float(src: str, name: str) -> float:
    m = re.search(rf"(?:var|const)\s+{re.escape(name)}\s*:\s*float\s*=\s*(-?[0-9]+(?:\.[0-9]+)?)", src)
    if not m:
        raise AssertionError(f"Could not find float '{name}' in GDScript source")
    return float(m.group(1))


def read_png_size(path: pathlib.Path) -> tuple[int, int]:
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise AssertionError(f"Invalid PNG signature in {path}")
    w, h = struct.unpack(">II", data[16:24])
    return w, h


# ---------------------------------------------------------------------------
# Reference Python Mirror of RunnerBody & RunnerCourse (using parsed GDScript constants)
# ---------------------------------------------------------------------------

class SimRunnerBody:
    def __init__(self, body_src: str) -> None:
        self.gravity = parse_gd_float(body_src, "gravity")
        self.fall_gravity_multiplier = parse_gd_float(body_src, "fall_gravity_multiplier")
        self.low_jump_velocity = parse_gd_float(body_src, "low_jump_velocity")
        self.hold_boost_accel = parse_gd_float(body_src, "hold_boost_accel")
        self.max_hold_time = parse_gd_float(body_src, "max_hold_time")
        self.jump_buffer_sec = parse_gd_float(body_src, "jump_buffer_sec")
        self.coyote_time_sec = parse_gd_float(body_src, "coyote_time_sec")
        self.land_anim_sec = parse_gd_float(body_src, "land_anim_sec")
        self.hitbox_width = parse_gd_float(body_src, "hitbox_width")
        self.hitbox_height = parse_gd_float(body_src, "hitbox_height")
        self.hitbox_foot_inset = parse_gd_float(body_src, "hitbox_foot_inset")
        self.reset()

    def reset(self) -> None:
        self.y = 0.0
        self.vel_y = 0.0
        self.on_ground = True
        self.is_jumping = False
        self.is_holding_jump = False
        self.is_high_jump_active = False
        self.hold_elapsed = 0.0
        self.jump_buffer_timer = 0.0
        self.coyote_timer = 0.0
        self.land_timer = 0.0
        self.just_jumped = False
        self.just_landed = False
        self.just_released_hold = False
        self.jumped_from_buffer = False
        self._release_pending = False

    def notify_press(self) -> None:
        self.jump_buffer_timer = self.jump_buffer_sec
        self._release_pending = False

    def notify_release(self) -> None:
        if self.is_holding_jump:
            self._release_pending = True

    def _begin_jump(self, is_held: bool, from_buffer: bool) -> None:
        self.on_ground = False
        self.is_jumping = True
        self.is_holding_jump = is_held
        self.is_high_jump_active = False
        self.hold_elapsed = 0.0
        self.vel_y = self.low_jump_velocity
        self.jump_buffer_timer = 0.0
        self.coyote_timer = 0.0
        self.land_timer = 0.0
        self._release_pending = False
        self.just_jumped = True
        self.jumped_from_buffer = from_buffer

    def step(self, delta: float, is_held: bool) -> None:
        self.just_jumped = False
        self.just_landed = False
        self.just_released_hold = False
        self.jumped_from_buffer = False

        dt = max(0.0, delta)
        if dt <= 0.0:
            return
        if self.land_timer > 0.0:
            self.land_timer = max(0.0, self.land_timer - dt)

        was_buffered = (not self.on_ground) and (self.jump_buffer_timer > 0.0)
        if self.on_ground:
            self.coyote_timer = self.coyote_time_sec
        else:
            self.coyote_timer = max(0.0, self.coyote_timer - dt)

        if self.is_holding_jump and (not is_held or self._release_pending):
            self.is_holding_jump = False
            self._release_pending = False
            self.just_released_hold = True

        if (self.on_ground or self.coyote_timer > 0.0) and self.jump_buffer_timer > 0.0:
            self._begin_jump(is_held, False)
        elif self.jump_buffer_timer > 0.0:
            self.jump_buffer_timer = max(0.0, self.jump_buffer_timer - dt)

        if not self.on_ground:
            rem = dt
            if self.is_jumping and self.is_holding_jump and is_held and self.hold_elapsed < self.max_hold_time and self.vel_y < 0.0:
                hold_dt = min(rem, self.max_hold_time - self.hold_elapsed)
                accel = self.gravity - self.hold_boost_accel
                next_vy = self.vel_y + accel * hold_dt
                self.y += (self.vel_y + next_vy) * 0.5 * hold_dt
                self.vel_y = next_vy
                self.hold_elapsed += hold_dt
                if self.hold_elapsed >= 0.09:
                    self.is_high_jump_active = True
                rem -= hold_dt
                if self.hold_elapsed >= self.max_hold_time - 1e-5:
                    self.is_holding_jump = False
                    self.just_released_hold = True

            if rem > 0.0:
                g = self.gravity * self.fall_gravity_multiplier if self.vel_y > 0.0 else self.gravity
                next_vy2 = self.vel_y + g * rem
                self.y += (self.vel_y + next_vy2) * 0.5 * rem
                self.vel_y = next_vy2

            if self.y >= 0.0:
                self.y = 0.0
                self.vel_y = 0.0
                self.on_ground = True
                self.is_jumping = False
                if self.is_holding_jump:
                    self.is_holding_jump = False
                    self.just_released_hold = True
                self.is_high_jump_active = False
                self.land_timer = self.land_anim_sec
                self.just_landed = True
                if self.jump_buffer_timer > 0.0:
                    self._begin_jump(is_held, was_buffered or True)

    def hitbox(self, x_center: float, ground_y: float) -> tuple[float, float, float, float]:
        foot_y = ground_y + self.y - self.hitbox_foot_inset
        return (
            x_center - self.hitbox_width * 0.5,
            foot_y - self.hitbox_height,
            self.hitbox_width,
            self.hitbox_height,
        )


def rects_intersect(a: tuple[float, float, float, float], b: tuple[float, float, float, float]) -> bool:
    ax, ay, aw, ah = a
    bx, by, bw, bh = b
    return ax < bx + bw and ax + aw > bx and ay < by + bh and ay + ah > by


class SimRunnerCourse:
    def __init__(self, course_src: str, seed: int) -> None:
        self.base_speed = parse_gd_float(course_src, "base_speed")
        self.max_speed = parse_gd_float(course_src, "max_speed")
        self.speed_ramp_per_sec = parse_gd_float(course_src, "speed_ramp_per_sec")
        self.first_obstacle_x = parse_gd_float(course_src, "first_obstacle_x")
        self.low_w = parse_gd_float(course_src, "LOW_WIDTH")
        self.low_h = parse_gd_float(course_src, "LOW_HEIGHT")
        self.high_w = parse_gd_float(course_src, "HIGH_WIDTH")
        self.high_h = parse_gd_float(course_src, "HIGH_HEIGHT")
        self.unlock_double_low = parse_gd_float(course_src, "UNLOCK_DOUBLE_LOW_SEC")
        self.unlock_quad_low = parse_gd_float(course_src, "UNLOCK_QUAD_LOW_SEC")
        self.unlock_double_high = parse_gd_float(course_src, "UNLOCK_DOUBLE_HIGH_SEC")
        self.tight_start_prob = parse_gd_float(course_src, "TIGHT_GAP_START_PROB")
        self.tight_end_prob = parse_gd_float(course_src, "TIGHT_GAP_END_PROB")
        self.tight_ramp_exp = parse_gd_float(course_src, "TIGHT_GAP_RAMP_EXP")
        self.inset_x = parse_gd_float(course_src, "HITBOX_INSET_X")
        self.inset_top = parse_gd_float(course_src, "HITBOX_INSET_TOP")
        self.rng = random.Random(seed)
        self.obstacles: list[dict] = []
        self._next_lead_x = self.first_obstacle_x
        self._next_id = 0
        self._last_kind = "LOW"
        self._high_streak = 0
        self._tight_streak = 0
        self._intro_2l = False
        self._intro_4l = False
        self._intro_2h = False
        self._pending_choice: tuple[str, int] | None = None

    def speed_at_time(self, t: float) -> float:
        return min(self.max_speed, self.base_speed + self.speed_ramp_per_sec * max(0.0, t))

    def distance_at_time(self, t: float) -> float:
        t = max(0.0, t)
        ramp_t = (self.max_speed - self.base_speed) / self.speed_ramp_per_sec
        if t <= ramp_t:
            return self.base_speed * t + 0.5 * self.speed_ramp_per_sec * t * t
        ramp_d = self.base_speed * ramp_t + 0.5 * self.speed_ramp_per_sec * ramp_t * ramp_t
        return ramp_d + self.max_speed * (t - ramp_t)

    def time_at_distance(self, d: float) -> float:
        d = max(0.0, d)
        ramp_t = (self.max_speed - self.base_speed) / self.speed_ramp_per_sec
        ramp_d = self.base_speed * ramp_t + 0.5 * self.speed_ramp_per_sec * ramp_t * ramp_t
        if d <= ramp_d:
            return (-self.base_speed + math.sqrt(self.base_speed ** 2 + 2.0 * self.speed_ramp_per_sec * d)) / self.speed_ramp_per_sec
        return ramp_t + (d - ramp_d) / self.max_speed

    def speed_at_distance(self, d: float) -> float:
        return min(self.max_speed, math.sqrt(self.base_speed ** 2 + 2.0 * self.speed_ramp_per_sec * max(0.0, d)))

    def _choose_variant(self, t: float, obs_idx: int) -> tuple[str, int]:
        if obs_idx < 2:
            return "LOW", 1
        if obs_idx == 2:
            return "HIGH", 1
        if t >= self.unlock_double_high and not self._intro_2h:
            self._intro_2h = True
            return "HIGH", 2
        if t >= self.unlock_quad_low and not self._intro_4l:
            self._intro_4l = True
            return "LOW", 4
        if t >= self.unlock_double_low and not self._intro_2l:
            self._intro_2l = True
            return "LOW", 2

        pool: list[tuple[str, int, float]] = []
        can_high = self._high_streak < 2
        if t < self.unlock_double_low:
            pool.append(("LOW", 1, 62.0))
            if can_high:
                pool.append(("HIGH", 1, 38.0 if self._last_kind != "HIGH" else 24.0))
        elif t < self.unlock_quad_low:
            pool.append(("LOW", 1, 42.0))
            pool.append(("LOW", 2, 28.0))
            if can_high:
                pool.append(("HIGH", 1, 30.0 if self._last_kind != "HIGH" else 20.0))
        elif t < self.unlock_double_high:
            pool.append(("LOW", 1, 34.0))
            pool.append(("LOW", 2, 20.0))
            pool.append(("LOW", 4, 22.0))
            if can_high:
                pool.append(("HIGH", 1, 24.0 if self._last_kind != "HIGH" else 16.0))
        else:
            pool.append(("LOW", 1, 28.0))
            pool.append(("LOW", 2, 16.0))
            pool.append(("LOW", 4, 20.0))
            if can_high:
                pool.append(("HIGH", 1, 16.0 if self._last_kind != "HIGH" else 12.0))
                pool.append(("HIGH", 2, 20.0 if self._last_kind != "HIGH" else 14.0))

        total_w = sum(w for _, _, w in pool)
        roll = self.rng.uniform(0.0, total_w)
        acc = 0.0
        for kind, count, w in pool:
            acc += w
            if roll <= acc:
                return kind, count
        return "LOW", 1

    def ensure_until(self, target_x: float) -> None:
        while self._next_lead_x <= target_x:
            approx_t = self.time_at_distance(self._next_lead_x)
            if self._pending_choice is not None:
                kind, count = self._pending_choice
                self._pending_choice = None
            else:
                kind, count = self._choose_variant(approx_t, self._next_id)

            unit_w = self.high_w if kind == "HIGH" else self.low_w
            total_w = unit_w * count
            h = self.high_h if kind == "HIGH" else self.low_h
            center_x = self._next_lead_x + total_w * 0.5
            trailing_x = self._next_lead_x + total_w
            spawn_t = self.time_at_distance(center_x)
            self._high_streak = (self._high_streak + 1) if kind == "HIGH" else 0

            spd = self.speed_at_distance(center_x)
            diff = max(0.0, min(1.0, (spd - self.base_speed) / (self.max_speed - self.base_speed)))
            max_tight_streak = 3 if diff >= 0.25 else 2
            can_be_tight = (self._next_id >= 3) and (kind == "LOW") and (count == 1) and (self._tight_streak < max_tight_streak)
            tight_prob = self.tight_start_prob + (self.tight_end_prob - self.tight_start_prob) * (diff ** self.tight_ramp_exp)

            if can_be_tight and self.rng.random() < tight_prob:
                gap_style = "TIGHT"
                self._tight_streak += 1
                est_next_t = self.time_at_distance(trailing_x + spd * 0.56)
                next_choice = self._choose_variant(est_next_t, self._next_id + 1)
                self._pending_choice = next_choice
                if next_choice[0] == "HIGH":
                    spacing = spd * self.rng.uniform(0.57, 0.63)
                else:
                    spacing = spd * self.rng.uniform(0.47, 0.54)
            else:
                self._tight_streak = 0
                needs_long = (kind == "HIGH") or (count >= 2)
                base_air = 0.86 if needs_long else 0.64
                if self.rng.random() < 0.24:
                    gap_style = "WIDE"
                    lo = 260.0 + (175.0 - 260.0) * diff
                    hi = 430.0 + (290.0 - 430.0) * diff
                    spacing = spd * base_air + 110.0 + self.rng.uniform(lo, hi)
                else:
                    gap_style = "MEDIUM"
                    lo = 45.0 + (10.0 - 45.0) * diff
                    hi = 185.0 + (85.0 - 185.0) * diff
                    spacing = spd * base_air + (110.0 if needs_long else 75.0) + self.rng.uniform(lo, hi)

            obs = {
                "id": self._next_id,
                "kind": kind,
                "count": count,
                "unit_w": unit_w,
                "x": center_x,
                "w": total_w,
                "h": h,
                "front_x": self._next_lead_x,
                "trail_x": trailing_x,
                "spawn_time": spawn_t,
                "gap_style": gap_style,
                "gap_dist": spacing,
            }
            self.obstacles.append(obs)

            self._last_kind = kind
            self._next_id += 1
            self._next_lead_x = trailing_x + spacing

    def obs_hitbox(self, obs: dict, ground_y: float) -> tuple[float, float, float, float]:
        w = max(8.0, obs["w"] - self.inset_x * 2.0)
        h = max(8.0, obs["h"] - self.inset_top)
        return (obs["x"] - w * 0.5, ground_y - h, w, h)


def build_runner_results(active_pids: list[int], elim_batches: list[dict]) -> dict[int, int]:
    raw: dict[int, int] = {}
    eliminated: set[int] = set()
    for batch in elim_batches:
        for pid in batch["pids"]:
            eliminated.add(pid)
            raw[pid] = batch["rank"]
    for pid in active_pids:
        if pid not in eliminated:
            raw[pid] = 1
    return raw


class TestG7RunnerPlaceholders(unittest.TestCase):
    def test_placeholder_art_exists_in_expected_game_art_folders(self) -> None:
        expected_pngs = {
            GAME_DIR / "art" / "objects" / "runner_obstacle_low.png": (256, 224),
            GAME_DIR / "art" / "objects" / "runner_obstacle_high.png": (256, 432),
            GAME_DIR / "art" / "background" / "runner_row_bg.png": (1280, 720),
            GAME_DIR / "art" / "background" / "runner_ground.png": (1280, 180),
            GAME_DIR / "art" / "ui" / "runner_rows_title_card.png": (800, 600),
            GAME_DIR / "art" / "ui" / "runner_rows_icon.png": (400, 300),
        }
        for path, expected_size in expected_pngs.items():
            self.assertTrue(path.is_file(), f"Missing placeholder PNG: {path}")
            self.assertEqual(read_png_size(path), expected_size, f"Unexpected dimensions for {path}")

        self.assertTrue(RUNNER_ART_MD.is_file(), "Missing game/minigames/runner/ART.md")
        art_md = RUNNER_ART_MD.read_text(encoding="utf-8")
        for rel in (
            "game/art/objects/runner_obstacle_low.png",
            "game/art/objects/runner_obstacle_high.png",
            "game/art/background/runner_row_bg.png",
            "game/art/background/runner_ground.png",
            "game/art/ui/runner_rows_title_card.png",
            "game/art/ui/runner_rows_icon.png",
        ):
            self.assertIn(rel, art_md, f"ART.md missing entry for {rel}")


class TestG7RunnerPhysicsAndBuffering(unittest.TestCase):
    def setUp(self) -> None:
        self.body_src = RUNNER_BODY_GD.read_text(encoding="utf-8")
        self.course_src = COURSE_GD.read_text(encoding="utf-8")
        self.low_h = parse_gd_float(self.course_src, "LOW_HEIGHT")
        self.high_h = parse_gd_float(self.course_src, "HIGH_HEIGHT")

    def _run_jump(self, hold_sec: float, fps: float = 60.0) -> tuple[float, float]:
        body = SimRunnerBody(self.body_src)
        dt = 1.0 / fps
        body.notify_press()
        t = 0.0
        peak = 0.0
        released = False
        for _ in range(int(fps * 2.0)):
            held = t < hold_sec
            if not held and not released:
                body.notify_release()
                released = True
            body.step(dt, held)
            peak = max(peak, -body.y)
            t += dt
            if t > 0.05 and body.on_ground:
                return peak, t
        return peak, t

    def test_low_and_high_jump_variants_and_clearances(self) -> None:
        instant_peak, instant_air = self._run_jump(0.0)
        tap_peak, tap_air = self._run_jump(0.05)
        mid_peak, _ = self._run_jump(0.15)
        high_peak, high_air = self._run_jump(0.32)

        # Low jump (tap) clears low obstacle with margin, but cannot clear high obstacle
        self.assertGreater(instant_peak, self.low_h + 10.0)
        self.assertGreater(tap_peak, self.low_h + 20.0)
        self.assertLess(tap_peak, self.high_h - 8.0)

        # High jump (hold) clears high obstacle with generous margin & stays inside 231u lane headroom
        self.assertGreater(high_peak, self.high_h + 35.0)
        self.assertLess(high_peak, 165.0)

        # Variable jump height increases monotonically with hold duration
        self.assertLess(instant_peak, tap_peak)
        self.assertLess(tap_peak, mid_peak)
        self.assertLess(mid_peak, high_peak)
        self.assertLess(instant_air, high_air)

    def test_framerate_independent_jump_height(self) -> None:
        p30, _ = self._run_jump(0.30, fps=30.0)
        p60, _ = self._run_jump(0.30, fps=60.0)
        p144, _ = self._run_jump(0.30, fps=144.0)
        self.assertLess(abs(p30 - p60), 1.0)
        self.assertLess(abs(p60 - p144), 1.0)

    def test_jump_buffering_pre_landing_tap_and_hold(self) -> None:
        dt = 1.0 / 60.0

        # 1. Press 4 frames (~67ms) before hitting ground and release early -> buffered LOW jump
        b = SimRunnerBody(self.body_src)
        b.on_ground = False
        b.y = -32.0
        b.vel_y = 480.0
        b.notify_press()
        b.step(dt, True)
        b.notify_release()
        jumped = False
        peak = 0.0
        for _ in range(70):
            b.step(dt, False)
            if b.just_jumped:
                jumped = True
                self.assertTrue(b.jumped_from_buffer)
            if jumped:
                peak = max(peak, -b.y)
                if b.on_ground and peak > 10.0:
                    break
        self.assertTrue(jumped, "Pressing a few frames before landing must jump on touchdown")
        self.assertGreater(peak, self.low_h + 10.0)
        self.assertLess(peak, self.high_h)

        # 2. Press 4 frames before hitting ground and KEEP HOLDING -> buffered HIGH jump!
        b2 = SimRunnerBody(self.body_src)
        b2.on_ground = False
        b2.y = -32.0
        b2.vel_y = 480.0
        b2.notify_press()
        jumped2 = False
        peak2 = 0.0
        for _ in range(90):
            b2.step(dt, True)
            if b2.just_jumped:
                jumped2 = True
            if jumped2:
                peak2 = max(peak2, -b2.y)
                if b2.on_ground and peak2 > 10.0:
                    break
        self.assertTrue(jumped2)
        self.assertGreater(peak2, self.high_h + 35.0, "Holding a buffered jump must still jump higher")

        # 3. Press too early (> jump_buffer_sec = 0.12s before landing) -> does NOT jump on landing
        b3 = SimRunnerBody(self.body_src)
        b3.on_ground = False
        b3.y = -110.0
        b3.vel_y = 200.0
        b3.notify_press()
        b3.step(dt, True)
        b3.notify_release()
        jumped3 = False
        for _ in range(40):
            b3.step(dt, False)
            if b3.just_jumped:
                jumped3 = True
        self.assertFalse(jumped3, "Expired jump buffer must not trigger on landing")

        # 4. Holding button continuously from jump #1 through landing (no fresh press) -> NO auto-pogo
        b4 = SimRunnerBody(self.body_src)
        b4.notify_press()
        jumps = 0
        for _ in range(90):
            b4.step(dt, True)
            if b4.just_jumped:
                jumps += 1
        self.assertEqual(jumps, 1, "Holding continuously without pressing again must not auto-jump")


class TestG7CourseAndRoundSimulation(unittest.TestCase):
    def setUp(self) -> None:
        self.body_src = RUNNER_BODY_GD.read_text(encoding="utf-8")
        self.course_src = COURSE_GD.read_text(encoding="utf-8")

    def test_course_determinism_variants_and_fair_spacing(self) -> None:
        c1 = SimRunnerCourse(self.course_src, seed=2027)
        c2 = SimRunnerCourse(self.course_src, seed=2027)
        dist_60s = c1.distance_at_time(60.0)
        c1.ensure_until(dist_60s)
        c2.ensure_until(dist_60s)

        self.assertEqual(c1.obstacles, c2.obstacles)

        # Verify faster speed ramp reaching 5x by 60 seconds and exact time <-> distance inverse
        self.assertGreaterEqual(c1.speed_ramp_per_sec, 18.0)
        self.assertAlmostEqual(c1.speed_at_time(60.0) / c1.base_speed, 5.0, places=2)
        prev_d = -1.0
        prev_s = 0.0
        for sec in range(0, 61):
            s = c1.speed_at_time(float(sec))
            d = c1.distance_at_time(float(sec))
            self.assertGreaterEqual(s, prev_s)
            self.assertGreater(d, prev_d)
            self.assertAlmostEqual(c1.time_at_distance(d), float(sec), places=4)
            prev_s, prev_d = s, d
        self.assertAlmostEqual(c1.speed_at_time(60.0), c1.max_speed, places=3)

        # Verify timed cluster unlocks: 2x LOW >= 15s, 4x LOW >= 30s, 2x HIGH >= 45s
        variants_seen: set[tuple[str, int]] = set()
        gap_styles_seen: set[str] = set()
        for obs in c1.obstacles:
            t = obs["spawn_time"]
            key = (obs["kind"], obs["count"])
            variants_seen.add(key)
            gap_styles_seen.add(obs["gap_style"])
            if obs["gap_style"] == "TIGHT":
                self.assertEqual(key, ("LOW", 1), "TIGHT gaps may only follow single LOW obstacles")
            if t < 14.99:
                self.assertEqual(obs["count"], 1, f"Cluster {key} appeared too early at {t:.2f}s")
            elif t < 29.99:
                self.assertNotEqual(key, ("LOW", 4), f"4x LOW appeared before 30s at {t:.2f}s")
                self.assertNotEqual(key, ("HIGH", 2), f"2x HIGH appeared before 45s at {t:.2f}s")
            elif t < 44.99:
                self.assertNotEqual(key, ("HIGH", 2), f"2x HIGH appeared before 45s at {t:.2f}s")

        self.assertEqual(
            variants_seen,
            {("LOW", 1), ("HIGH", 1), ("LOW", 2), ("LOW", 4), ("HIGH", 2)},
            "All 5 obstacle variants (1x/2x/4x LOW, 1x/2x HIGH) must appear within the 60-second round",
        )
        self.assertEqual(gap_styles_seen, {"TIGHT", "MEDIUM", "WIDE"}, "Course must vary spacing across TIGHT, MEDIUM, and WIDE")

        # Verify tight gaps are available early (<30s) AND ramp up to higher probability later (30s+)
        self.assertLess(c1.tight_start_prob, c1.tight_end_prob)
        early_tight = 0
        early_eligible = 0
        late_tight = 0
        late_eligible = 0
        for s in range(100, 140):
            cs = SimRunnerCourse(self.course_src, seed=s)
            cs.ensure_until(cs.distance_at_time(60.0))
            for o in cs.obstacles:
                if o["id"] >= 3 and o["kind"] == "LOW" and o["count"] == 1:
                    if o["spawn_time"] < 30.0:
                        early_eligible += 1
                        if o["gap_style"] == "TIGHT":
                            early_tight += 1
                    else:
                        late_eligible += 1
                        if o["gap_style"] == "TIGHT":
                            late_tight += 1
        self.assertGreater(early_tight, 0, "Tight gaps must be available in the first 30s")
        self.assertGreater(late_tight / max(1, late_eligible), early_tight / max(1, early_eligible), "Tight gap rate must ramp up later in the round")

        # Verify trail-to-lead spacing respects tight vs. standard recovery bounds
        for i in range(1, len(c1.obstacles)):
            prev_o = c1.obstacles[i - 1]
            cur_o = c1.obstacles[i]
            gap = cur_o["front_x"] - prev_o["trail_x"]
            spd = c1.speed_at_distance(prev_o["x"])
            if prev_o["gap_style"] == "TIGHT":
                self.assertGreaterEqual(gap, spd * 0.45, f"Tight gap too short at #{i}")
                self.assertLessEqual(gap, spd * 0.65, f"Tight gap not actually tight at #{i}")
            else:
                needs_long = prev_o["kind"] == "HIGH" or prev_o["count"] >= 2
                min_safe = spd * (0.84 if needs_long else 0.62) + 60.0
                self.assertGreaterEqual(gap, min_safe, f"Unsafe non-tight gap at #{i}")

        # 1. Verify a smart runner (LOW tap for 1x LOW, HOLD for 2x/4x LOW & 1x/2x HIGH)
        #    clears the ENTIRE 60-second course including all tight gaps with ZERO collisions!
        def simulate_course(always_max_hold: bool) -> int:
            body = SimRunnerBody(self.body_src)
            ground_y = 96.0
            dt = 1.0 / 60.0
            t = 0.0
            hold_rem = 0.0
            triggered_ids: set[int] = set()
            hits = 0
            hit_obs_ids: set[int] = set()
            while t < 60.0:
                track_x = c1.distance_at_time(t)
                spd = c1.speed_at_time(t)
                want_held = False
                if hold_rem > 0.0:
                    hold_rem -= dt
                    want_held = hold_rem > 0.0
                    if not want_held:
                        body.notify_release()
                else:
                    for obs in c1.obstacles:
                        if obs["trail_x"] >= track_x - 10.0:
                            if obs["id"] not in triggered_ids:
                                lead_s = 0.22 if obs["kind"] == "HIGH" else 0.13
                                if obs["front_x"] - track_x <= spd * lead_s and (body.on_ground or (body.vel_y > 0.0 and abs(body.y) < 38.0)):
                                    triggered_ids.add(obs["id"])
                                    body.notify_press()
                                    if always_max_hold or obs["kind"] == "HIGH" or obs["count"] >= 4:
                                        hold_rem = 0.30
                                    elif obs["count"] == 2:
                                        hold_rem = 0.18
                                    else:
                                        hold_rem = 0.02
                                    want_held = True
                            break
                body.step(dt, want_held)
                p_box = body.hitbox(track_x, ground_y)
                for obs in c1.obstacles:
                    if abs(obs["x"] - track_x) < 220.0 and obs["id"] not in hit_obs_ids:
                        if rects_intersect(p_box, c1.obs_hitbox(obs, ground_y)):
                            hits += 1
                            hit_obs_ids.add(obs["id"])
                t += dt
            return hits

        self.assertEqual(
            simulate_course(always_max_hold=False),
            0,
            "Smart runner using low taps on 1x LOW and holds on HIGH/2x/4x must clear all 60s cleanly",
        )
        self.assertGreater(
            simulate_course(always_max_hold=True),
            0,
            "Always holding max jump must get punished on tight follow-up obstacles (giving players a real reason to low jump)",
        )

        # Verify info.tres and RunnerRows cap round time to 60 seconds (1 minute)
        # and wire post-round victory run-out so survivors clear obstacles instead of colliding.
        self.assertIn("round_seconds = 60.0", RUNNER_INFO_TRES.read_text(encoding="utf-8"))
        rr_src = RUNNER_ROWS_GD.read_text(encoding="utf-8")
        self.assertIn("DEFAULT_ROUND_SECONDS: float = 60.0", rr_src)
        self.assertIn("begin_finish_runout", rr_src)
        self.assertIn("step_victory_runout", rr_src)
        lane_src = RUNNER_LANE_GD.read_text(encoding="utf-8")
        self.assertIn("is_clear_for_victory", lane_src)
        self.assertIn("step_victory_runout", lane_src)
        self.assertIn("_draw_speed_lines", lane_src)
        # Verify RunnerRows / RunnerLane support in-place Ready Check jumping from idle pose
        self.assertIn("func enter_ready_mode", rr_src)
        self.assertIn("func exit_ready_mode", rr_src)
        self.assertIn("func handles_ready_audio", rr_src)
        self.assertIn("func get_player_ready_anchor", rr_src)
        self.assertIn("step_ready_practice", lane_src)
        self.assertIn("step_ready_settle", lane_src)
        self.assertIn("get_ready_world_center", lane_src)
        self.assertIn('body.get_anim_name(&"idle")', lane_src)

    def test_32_player_round_placements_and_scoreboard_points(self) -> None:
        """Simulates a full 32-player round (28 bots + 4 keyboard players) plus ties & time-limit."""
        active_pids = list(range(32))
        # Simulate gradual eliminations with one simultaneous 2-player KO and 1 final survivor
        elim_batches: list[dict] = []
        remaining = 32
        t = 3.0
        # Eliminate pids 31 down to 3 one by one, except 10 & 11 crash on the exact same tick!
        idx = 31
        while idx >= 1:
            if idx == 11:
                batch = [10, 11]
                remaining -= 2
                elim_batches.append({"pids": batch, "rank": remaining + 1, "time": t})
                idx -= 2
            else:
                remaining -= 1
                elim_batches.append({"pids": [idx], "rank": remaining + 1, "time": t})
                idx -= 1
            t += 1.4

        raw = build_runner_results(active_pids, elim_batches)
        norm = normalize_placements(raw)
        pts = calculate_round_points(raw)

        # Winner (pid 0) is 1st -> 35 pts in a 32-player game (Section 4e table)
        self.assertEqual(norm[0], 1)
        self.assertEqual(pts[0], 35)
        self.assertEqual(norm[1], 2)
        self.assertEqual(pts[1], 32)
        self.assertEqual(norm[2], 3)
        self.assertEqual(pts[2], 30)
        # Simultaneous KO pair (pids 10 and 11) share the exact same rank & averaged rounded-up points
        self.assertEqual(norm[10], norm[11])
        self.assertEqual(pts[10], pts[11])
        # Last place (pid 31) gets 1 pt
        self.assertEqual(norm[31], 32)
        self.assertEqual(pts[31], 1)

        # Time-limit scenario: 3 survivors tie for 1st out of 8 players
        # Places 1, 2, 3 in N=8 are 11, 8, 6 -> sum=25, ceil(25/3) = 9 pts each
        raw_timeout = build_runner_results(
            list(range(8)),
            [
                {"pids": [7], "rank": 8, "time": 8.0},
                {"pids": [6], "rank": 7, "time": 14.0},
                {"pids": [5], "rank": 6, "time": 22.0},
                {"pids": [4], "rank": 5, "time": 35.0},
                {"pids": [3], "rank": 4, "time": 48.0},
            ],
        )
        pts_timeout = calculate_round_points(raw_timeout)
        self.assertEqual(pts_timeout[0], 9)
        self.assertEqual(pts_timeout[1], 9)
        self.assertEqual(pts_timeout[2], 9)
        self.assertEqual(pts_timeout[3], 5)
        self.assertEqual(pts_timeout[7], 1)


class TestG7FilesAndWiringIntegrity(unittest.TestCase):
    def test_required_files_and_wiring(self) -> None:
        required = [
            RUNNER_BODY_GD,
            COURSE_GD,
            RUNNER_BOT_GD,
            RUNNER_DEMO_GD,
            RUNNER_LANE_GD,
            RUNNER_LANE_TSCN,
            RUNNER_ROWS_GD,
            RUNNER_ROWS_TSCN,
            RUNNER_INFO_TRES,
            RUNNER_ART_MD,
            TEST_RUNNER_G7_GD,
        ]
        for path in required:
            self.assertTrue(path.is_file(), f"Missing required G7 file: {path}")

        # Verify MinigameRegistry includes Runner Rows
        reg_src = REGISTRY_GD.read_text(encoding="utf-8")
        self.assertIn("res://minigames/runner/runner_rows/info.tres", reg_src)

        # Verify all res:// paths referenced inside info.tres exist on disk
        info_src = RUNNER_INFO_TRES.read_text(encoding="utf-8")
        for res_path in re.findall(r'"(res://[^"]+)"', info_src):
            disk_path = GAME_DIR / res_path.removeprefix("res://")
            self.assertTrue(disk_path.is_file(), f"info.tres references missing file: {res_path}")
        self.assertIn('id = "runner_rows"', info_src)
        self.assertIn("layout = 1", info_src)  # SPLIT

        # Verify scene root types match GDScript inheritance
        self.assertIn('[node name="RunnerRows" type="Node"]', RUNNER_ROWS_TSCN.read_text(encoding="utf-8"))
        self.assertIn('[node name="RunnerLane" type="Node2D"]', RUNNER_LANE_TSCN.read_text(encoding="utf-8"))

        # Verify RunnerRows wires SplitScreen ROWS, Players input, Sfx sustained notes, and RunnerBot
        rr_src = RUNNER_ROWS_GD.read_text(encoding="utf-8")
        for sym in (
            "class_name RunnerRows",
            "extends Minigame",
            "SplitScreen.Strategy.ROWS",
            "Players.player_pressed",
            "Players.player_released",
            "Players.is_held",
            "Sfx.note_on",
            "Sfx.note_off",
            "Sfx.play_hit",
            "RunnerCourse",
            "RunnerBot",
            "mark_eliminated",
            "build_results",
            "finish_round",
        ):
            self.assertIn(sym, rr_src, f"Missing '{sym}' in runner_rows.gd")

        # Verify RunnerLane preloads all placeholder art under res://art/
        lane_src = RUNNER_LANE_GD.read_text(encoding="utf-8")
        for art_ref in (
            "res://art/background/runner_row_bg.png",
            "res://art/background/runner_ground.png",
            "res://art/objects/runner_obstacle_low.png",
            "res://art/objects/runner_obstacle_high.png",
        ):
            self.assertIn(art_ref, lane_src, f"RunnerLane missing art reference: {art_ref}")

        # Verify RunnerBody has jump buffering and variable hold height
        body_src = RUNNER_BODY_GD.read_text(encoding="utf-8")
        for sym in (
            "jump_buffer_sec",
            "jump_buffer_timer",
            "hold_boost_accel",
            "max_hold_time",
            "low_jump_velocity",
            "notify_press",
            "notify_release",
        ):
            self.assertIn(sym, body_src, f"Missing '{sym}' in runner_body.gd")

        # Verify RunnerDemo shows live running with low and high obstacles & is wired in MinigameShell
        demo_src = RUNNER_DEMO_GD.read_text(encoding="utf-8")
        for sym in (
            "class_name RunnerDemo",
            "RunnerBody",
            "runner_obstacle_low.png",
            "runner_obstacle_high.png",
            "runner_row_bg.png",
            "runner_ground.png",
            "prompt_changed",
        ):
            self.assertIn(sym, demo_src, f"Missing '{sym}' in runner_demo.gd")

        shell_src = SHELL_GD.read_text(encoding="utf-8")
        for sym in (
            "RunnerDemo",
            "_uses_runner_demo",
            "host_practice",
            "_is_practice",
            "complete_practice_round",
            "PRACTICE_DURATION_SEC",
        ):
            self.assertIn(sym, shell_src, f"Missing '{sym}' in minigame_shell.gd")

        # Verify Host X Practice mode (30s, unscored), Nintendo controller auto-detection,
        # and that KEY_P never interferes with any of the 32 player character keys.
        self.assertIn("host_practice={", PROJECT_GODOT.read_text(encoding="utf-8"))
        hub_src = BUTTON_HUB_GD.read_text(encoding="utf-8")
        for sym in (
            '&"host_practice"',
            "JOY_BUTTON_X",
            "JOY_BUTTON_Y",
            "KEY_P",
            'DEFAULT_GAMEPAD_LAYOUT: String = "nintendo"',
            "extract_vendor_id_hex",
            "detect_gamepad_layout",
            "is_nintendo_gamepad_name",
            "uses_nintendo_face_layout",
            "set_gamepad_layout_mode",
        ):
            self.assertIn(sym, hub_src, f"Missing '{sym}' in button_hub.gd")
        m_slots = re.search(r"const SLOT_KEYCODES: Array\[Key\] = \[(.*?)\]", hub_src, re.S)
        self.assertIsNotNone(m_slots)
        self.assertNotIn("KEY_P", m_slots.group(1), "KEY_P must not be used as a player character key")
        self.assertIn("practice_pressed", HOST_CURSOR_GD.read_text(encoding="utf-8"))
        gm_src = GAME_MANAGER_GD.read_text(encoding="utf-8")
        for sym in ("PRACTICE_DURATION_SEC: float = 30.0", "func start_practice", "func complete_practice_round"):
            self.assertIn(sym, gm_src, f"Missing '{sym}' in game_manager.gd")
        menu_src = MENU_GD.read_text(encoding="utf-8")
        self.assertIn("practice_pressed", menu_src)
        self.assertIn("GameManager.start_practice", menu_src)
        self.assertIn("set_gamepad_layout", menu_src)

        # Godot 4 static typing guards across all new/touched GDScript files
        split_gd = GAME_DIR / "core" / "split_screen.gd"
        split_src = split_gd.read_text(encoding="utf-8")
        for sym in ("map_world_point_to_cell_screen", "get_cell_screen_rect", "world_to_screen"):
            self.assertIn(sym, split_src, f"Missing '{sym}' in split_screen.gd")

        for gd_path in (
            RUNNER_BODY_GD,
            COURSE_GD,
            RUNNER_BOT_GD,
            RUNNER_DEMO_GD,
            RUNNER_LANE_GD,
            RUNNER_ROWS_GD,
            TEST_RUNNER_G7_GD,
            REGISTRY_GD,
            GAME_MANAGER_GD,
            BUTTON_HUB_GD,
            HOST_CURSOR_GD,
            MENU_GD,
            SHELL_GD,
            split_gd,
        ):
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
