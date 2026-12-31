"""Automated verification checks for Stage 9 — Post-Celebration Basketball (G13).

Run with:
    python3 -m unittest game/tools/test_g13_basketball_checks.py -v
"""

from __future__ import annotations

import math
import pathlib
import re
import struct
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
GAME_DIR = REPO_ROOT / "game"

POD_DIR = GAME_DIR / "minigames" / "pod_platformer"
BBALL_DIR = POD_DIR / "basketball"

RULES_GD = BBALL_DIR / "basketball_rules.gd"
COURT_GD = BBALL_DIR / "basketball_court.gd"
BOT_GD = BBALL_DIR / "basketball_bot.gd"
GAME_GD = BBALL_DIR / "basketball.gd"
GAME_TSCN = BBALL_DIR / "basketball.tscn"
DEMO_GD = BBALL_DIR / "basketball_demo.gd"
INFO_1V1 = BBALL_DIR / "info_1v1.tres"
INFO_2V2 = BBALL_DIR / "info_2v2.tres"
ART_MD = POD_DIR / "ART.md"

POD_RULES_GD = POD_DIR / "shared" / "pod_platformer_rules.gd"
POD_RIG_GD = POD_DIR / "shared" / "pod_rig.gd"
REGISTRY_GD = GAME_DIR / "autoload" / "minigame_registry.gd"
SHELL_GD = GAME_DIR / "core" / "minigame_shell.gd"
GEN_SCRIPT = GAME_DIR / "tools" / "generate_basketball_placeholders.py"
TEST_GD = GAME_DIR / "tools" / "test_basketball_g13.gd"

from game.tools.test_g5_checks import calculate_round_points, normalize_placements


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


def py_round_robin(team_count: int) -> list[dict]:
    """Python mirror of BasketballRules.generate_round_robin_rounds()."""
    if team_count < 2:
        return []
    has_bye = (team_count % 2) == 1
    slots = list(range(team_count)) + ([-1] if has_bye else [])
    m = len(slots)
    half = m // 2
    rounds = []
    for r in range(m - 1):
        matches = []
        bye_team = -1
        for k in range(half):
            ta = slots[k]
            tb = slots[m - 1 - k]
            if ta == -1:
                bye_team = tb
            elif tb == -1:
                bye_team = ta
            else:
                if (r + k) % 2 == 0:
                    matches.append((ta, tb))
                else:
                    matches.append((tb, ta))
        rounds.append({"round_num": r + 1, "matches": matches, "bye_team": bye_team})
        slots = [slots[0], slots[-1]] + slots[1:-1]
    return rounds


def py_bracket_seed_order(b_size: int) -> list[int]:
    if b_size <= 2:
        return [0, 1]
    if b_size <= 4:
        return [0, 3, 1, 2]
    return [0, 7, 3, 4, 1, 6, 2, 5]


def py_simulate_knockout(seeded: list[int], pick_higher_seed: bool = True) -> tuple[int, list[str]]:
    """Simulates full single-elimination knockout progression from seeded list."""
    n = len(seeded)
    b_size = 2
    while b_size < n:
        b_size *= 2
    slots = [seeded[idx] if idx < n else -1 for idx in py_bracket_seed_order(b_size)]
    round_names = []
    while len(slots) > 1:
        label = "CHAMPIONSHIP FINAL" if len(slots) <= 2 else ("SEMIFINALS" if len(slots) <= 4 else "QUARTERFINALS")
        round_names.append(label)
        next_slots = []
        for i in range(0, len(slots), 2):
            a, b = slots[i], slots[i + 1]
            if a >= 0 and b >= 0:
                next_slots.append(a if pick_higher_seed else b)
            elif a >= 0:
                next_slots.append(a)
            elif b >= 0:
                next_slots.append(b)
        slots = next_slots
    return slots[0], round_names


class TestG13PlaceholdersAndArtChecklist(unittest.TestCase):
    def test_placeholder_art_exists_with_expected_dimensions(self) -> None:
        expected_pngs = {
            GAME_DIR / "art" / "background" / "bball_court_bg.png": (1920, 1080),
            GAME_DIR / "art" / "objects" / "bball_ball.png": (128, 128),
            GAME_DIR / "art" / "objects" / "bball_hoop_left.png": (256, 384),
            GAME_DIR / "art" / "objects" / "bball_hoop_right.png": (256, 384),
            GAME_DIR / "art" / "objects" / "bball_swipe_fx.png": (192, 192),
            GAME_DIR / "art" / "ui" / "pod_basketball_1v1_title_card.png": (800, 600),
            GAME_DIR / "art" / "ui" / "pod_basketball_1v1_icon.png": (400, 300),
            GAME_DIR / "art" / "ui" / "pod_basketball_2v2_title_card.png": (800, 600),
            GAME_DIR / "art" / "ui" / "pod_basketball_2v2_icon.png": (400, 300),
        }
        for path, dims in expected_pngs.items():
            self.assertTrue(path.is_file(), f"Missing Stage 9 placeholder PNG: {path}")
            self.assertEqual(read_png_size(path), dims, f"Unexpected dimensions for {path}")

        art_md = ART_MD.read_text(encoding="utf-8")
        for path in expected_pngs:
            rel = str(path.relative_to(REPO_ROOT)).replace("\\", "/")
            self.assertIn(rel, art_md, f"ART.md missing entry for {rel}")

        gen_src = GEN_SCRIPT.read_text(encoding="utf-8")
        self.assertIn("if force or not path.exists():", gen_src)


class TestG13PhysicsTrajectoryAndTournamentMath(unittest.TestCase):
    def setUp(self) -> None:
        self.rules_src = RULES_GD.read_text(encoding="utf-8")
        self.pod_rules_src = POD_RULES_GD.read_text(encoding="utf-8")

    def test_pod_jump_clears_solid_pod_collision_height(self) -> None:
        gravity = parse_gd_float(self.pod_rules_src, "GRAVITY")
        jump_vel = parse_gd_float(self.pod_rules_src, "JUMP_VELOCITY")
        col_h = parse_gd_float(self.pod_rules_src, "POD_COLLISION_HEIGHT")
        col_w = parse_gd_float(self.pod_rules_src, "POD_COLLISION_WIDTH")
        max_jump_h = (jump_vel * jump_vel) / (2.0 * gravity)

        self.assertGreater(col_w, 120.0)
        self.assertGreater(
            max_jump_h,
            col_h + 90.0,
            f"Max jump ({max_jump_h:.1f}px) must comfortably clear solid pod height ({col_h:.1f}px)",
        )
        self.assertIn("static func resolve_pod_collisions(", self.pod_rules_src)

    def test_power_charge_ballistics_and_skill_curve(self) -> None:
        g = parse_gd_float(self.rules_src, "BALL_GRAVITY")
        v_min = parse_gd_float(self.rules_src, "BALL_POWER_MIN_SPEED")
        v_max = parse_gd_float(self.rules_src, "BALL_POWER_MAX_SPEED")
        ang_far = parse_gd_float(self.rules_src, "BALL_ANGLE_FAR_DEG")
        ang_close = parse_gd_float(self.rules_src, "BALL_ANGLE_CLOSE_DEG")
        steepen_dist = parse_gd_float(self.rules_src, "BALL_ANGLE_STEEPEN_DIST")

        self.assertAlmostEqual(parse_gd_float(self.rules_src, "DEFAULT_MATCH_SECONDS"), 120.0, places=3)
        self.assertAlmostEqual(parse_gd_float(self.rules_src, "OFF_BALL_SPEED_MULT"), 1.0, places=3)
        self.assertAlmostEqual(parse_gd_float(self.rules_src, "BALL_CARRIER_SPEED_MULT"), 1.0, places=3)
        self.assertLess(
            parse_gd_float(self.rules_src, "CHARGE_MOVE_SPEED_MULT"),
            0.50,
            "Starting/charging a shot must noticeably slow grounded feet",
        )
        self.assertGreater(parse_gd_float(self.rules_src, "STEAL_LUNGE_SPEED"), 350.0)
        self.assertAlmostEqual(parse_gd_float(self.rules_src, "STEAL_WHIFF_RECOVERY_SEC"), 1.0, places=3)
        self.assertGreater(parse_gd_float(self.rules_src, "PUMP_FAKE_MAX_HOLD_SEC"), 0.10)
        self.assertAlmostEqual(parse_gd_float(self.rules_src, "HOT_ZONE_MIN_BODY_OVERLAP"), 0.60, places=3)
        self.assertGreater(parse_gd_float(self.rules_src, "HOT_ZONE_HEIGHT"), 250.0)
        self.assertIn("static func is_body_in_hot_zone(", self.rules_src)
        self.assertIn("static func pick_hot_zone_index(", self.rules_src, "Hot Zone relocates between points")
        self.assertIn("static func get_hot_zone_rects(", self.rules_src)

        vy_min = parse_gd_float(self.rules_src, "TIPOFF_TOSS_MIN_VEL_Y")
        vy_max = parse_gd_float(self.rules_src, "TIPOFF_TOSS_MAX_VEL_Y")
        self.assertLess(vy_max, vy_min - 300.0, "Tip-off toss velocity must vary noticeably in height")
        self.assertLess(vy_min, -300.0, "Tip-off should pop upward from center court")

        # Verify true physical power curve: closer shots require strictly LESS power than deeper shots,
        # and every distance from paint to deep half-court arrives cleanly descending into the rim!
        rim_x, rim_y = 1734.0, 586.0
        prev_power = -1.0
        for dist_x in [140.0, 320.0, 600.0, 774.0, 1100.0]:
            ox, oy = rim_x - dist_x, 918.0
            t = max(0.0, min(1.0, (steepen_dist - dist_x) / 460.0))
            deg = ang_far + (ang_close - ang_far) * t
            rad = math.radians(deg)
            h = oy - rim_y
            denom = 2.0 * (math.cos(rad) ** 2) * (dist_x * math.tan(rad) - h)
            self.assertGreater(denom, 10.0)
            v = math.sqrt((g * dist_x * dist_x) / denom)
            power = (v - v_min) / (v_max - v_min)
            self.assertGreater(power, 0.05)
            self.assertLess(power, 0.96)
            self.assertGreater(power, prev_power, "Deeper shots must require strictly higher charge power")
            prev_power = power
            t_hit = dist_x / (v * math.cos(rad))
            vy_hit = -v * math.sin(rad) + g * t_hit
            self.assertGreater(vy_hit, 150.0, f"Ball must descend cleanly through rim at dist={dist_x}")

    def test_full_round_robin_covers_every_pair_exactly_once(self) -> None:
        for team_count in range(2, 9):
            rounds = py_round_robin(team_count)
            expected_rounds = team_count - 1 if team_count % 2 == 0 else team_count
            self.assertEqual(len(rounds), expected_rounds, f"Wrong RR round count for {team_count} teams")

            seen_pairs: set[tuple[int, int]] = set()
            bye_counts = {t: 0 for t in range(team_count)}
            for rd in rounds:
                used_this_round: set[int] = set()
                for a, b in rd["matches"]:
                    self.assertNotEqual(a, b)
                    self.assertNotIn(a, used_this_round)
                    self.assertNotIn(b, used_this_round)
                    used_this_round.add(a)
                    used_this_round.add(b)
                    pair = (min(a, b), max(a, b))
                    self.assertNotIn(pair, seen_pairs, f"Duplicate matchup {pair} for {team_count} teams")
                    seen_pairs.add(pair)
                if rd["bye_team"] >= 0:
                    self.assertNotIn(rd["bye_team"], used_this_round)
                    bye_counts[rd["bye_team"]] += 1

            expected_pair_count = team_count * (team_count - 1) // 2
            self.assertEqual(len(seen_pairs), expected_pair_count)
            if team_count % 2 == 1:
                self.assertTrue(all(v == 1 for v in bye_counts.values()), "Each team gets exactly 1 bye when odd")

    def test_knockout_bracket_handles_2_to_8_teams_and_protects_top_seeds(self) -> None:
        for n in range(2, 9):
            seeded = list(range(n))
            champ, round_names = py_simulate_knockout(seeded, pick_higher_seed=True)
            self.assertEqual(champ, 0, f"#1 seed should win when higher seed always wins (n={n})")
            self.assertEqual(round_names[-1], "CHAMPIONSHIP FINAL")
            if n == 2:
                self.assertEqual(round_names, ["CHAMPIONSHIP FINAL"])
            elif n in (3, 4):
                self.assertEqual(round_names, ["SEMIFINALS", "CHAMPIONSHIP FINAL"])
            else:
                self.assertEqual(round_names, ["QUARTERFINALS", "SEMIFINALS", "CHAMPIONSHIP FINAL"])

    def test_2v2_and_1v1_tournament_team_scoring(self) -> None:
        # 2v2 with 8 pods (4 teams of 2 pods = 8 players per team, N = 32)
        raw_2v2 = {}
        for p in range(8):
            raw_2v2[p] = 1        # Team 0 (Pods 1+2): Champion (1st)
        for p in range(8, 16):
            raw_2v2[p] = 2        # Team 1 (Pods 3+4): Runner-up (2nd)
        for p in range(16, 24):
            raw_2v2[p] = 3        # Team 2 (Pods 5+6): 3rd
        for p in range(24, 32):
            raw_2v2[p] = 4        # Team 3 (Pods 7+8): 4th
        norm = normalize_placements(raw_2v2)
        pts = calculate_round_points(raw_2v2, [])
        self.assertEqual(norm[0], 1)
        self.assertEqual(norm[7], 1)
        self.assertEqual(norm[8], 9)
        self.assertGreater(pts[0], pts[8])
        self.assertGreater(pts[8], pts[16])
        self.assertGreater(pts[16], pts[24])


class TestG13FilesAndWiringIntegrity(unittest.TestCase):
    def test_required_files_modes_and_wiring(self) -> None:
        for path in [
            RULES_GD,
            COURT_GD,
            BOT_GD,
            GAME_GD,
            GAME_TSCN,
            DEMO_GD,
            INFO_1V1,
            INFO_2V2,
            ART_MD,
            GEN_SCRIPT,
            TEST_GD,
        ]:
            self.assertTrue(path.is_file(), f"Missing required G13 Basketball file: {path}")

        reg_src = REGISTRY_GD.read_text(encoding="utf-8")
        self.assertIn("res://minigames/pod_platformer/basketball/info_1v1.tres", reg_src)
        self.assertIn("res://minigames/pod_platformer/basketball/info_2v2.tres", reg_src)

        shell_src = SHELL_GD.read_text(encoding="utf-8")
        self.assertIn("BasketballDemo", shell_src)
        self.assertIn("_uses_basketball_demo", shell_src)

        rig_src = POD_RIG_GD.read_text(encoding="utf-8")
        self.assertIn("RigMode", rig_src)
        self.assertIn("step_basketball_pod", rig_src)
        self.assertIn("basketball_shot", rig_src)
        self.assertIn("pump_faked", rig_src)
        self.assertIn("steal_swiped", rig_src)
        self.assertNotIn("midair_swatted", rig_src)
        self.assertIn("apply_steal_whiff_recovery", rig_src)
        self.assertNotIn("ball_aim_points", rig_src, "Full dotted trajectory arc must be removed in favor of short launch arrow + power meter")

        info_1 = INFO_1V1.read_text(encoding="utf-8")
        self.assertIn('id = "pod_basketball_1v1"', info_1)
        self.assertIn("needs_full_pods = true", info_1)
        self.assertIn("min_pods = 2", info_1)
        self.assertIn('"mode": "1v1"', info_1)
        self.assertIn("round_seconds = 120.0", info_1)

        info_2 = INFO_2V2.read_text(encoding="utf-8")
        self.assertIn('id = "pod_basketball_2v2"', info_2)
        self.assertIn("needs_full_pods = true", info_2)
        self.assertIn("min_pods = 4", info_2)
        self.assertIn('"mode": "2v2"', info_2)
        self.assertIn("round_seconds = 120.0", info_2)

        court_src = COURT_GD.read_text(encoding="utf-8")
        self.assertIn("resolve_pod_collisions", court_src)
        self.assertIn("OVERTIME! NEXT BASKET WINS!", court_src)
        self.assertIn("compute_tipoff_toss", court_src)
        self.assertIn("can_steal_from_carrier", court_src)
        self.assertIn("SHOOT RIGHT", court_src)
        self.assertIn("BLOCKED!", court_src)
        self.assertNotIn("SWATTED!", court_src)
        self.assertIn("WHIFF!", court_src)
        self.assertIn("FAKE!", court_src)
        self.assertIn("3PT HOT ZONE", court_src)
        self.assertIn("is_body_in_hot_zone", court_src)
        self.assertNotIn("THREE_POINT_DIST_X", court_src)
        for tex in [
            "bball_court_bg.png",
            "bball_ball.png",
            "bball_hoop_left.png",
            "bball_hoop_right.png",
        ]:
            self.assertIn(tex, court_src, f"BasketballCourt missing texture preload for {tex}")

        game_src = GAME_GD.read_text(encoding="utf-8")
        self.assertIn("ROUND_READY", game_src)
        self.assertIn("ROUND_COUNTDOWN", game_src)
        self.assertIn("_enter_round_ready_confirmation", game_src)
        self.assertIn("FIND YOUR COURT & TAP READY!", game_src)
        self.assertIn("Sfx.play_note(pid)", game_src)
        self.assertNotIn("play_player_note", game_src)
        rules_src = RULES_GD.read_text(encoding="utf-8")
        self.assertIn("Vector2(0.0, toss_vy)", rules_src)

        menu_src = (GAME_DIR / "scenes" / "menu" / "menu.gd").read_text(encoding="utf-8")
        self.assertIn("panel.clip_contents = true", menu_src)
        self.assertIn("tag_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART", menu_src)
        self.assertIn("OVERRUN_TRIM_ELLIPSIS", menu_src)
        self.assertIn("_apply_page_focus.call_deferred", menu_src)


if __name__ == "__main__":
    unittest.main()
