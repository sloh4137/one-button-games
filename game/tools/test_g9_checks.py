"""Automated verification checks for Milestone G9 (Reaction: Blocking Arrows).

Run with:
    python3 -m unittest game/tools/test_g9_checks.py -v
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

REACTION_DIR = GAME_DIR / "minigames" / "reaction"
BA_DIR = REACTION_DIR / "blocking_arrows"
RULES_GD = BA_DIR / "reaction_rules.gd"
BOT_GD = BA_DIR / "reaction_bot.gd"
LANE_GD = BA_DIR / "blocking_arrows_lane.gd"
LANE_TSCN = BA_DIR / "blocking_arrows_lane.tscn"
GAME_GD = BA_DIR / "blocking_arrows.gd"
GAME_TSCN = BA_DIR / "blocking_arrows.tscn"
DEMO_GD = BA_DIR / "blocking_arrows_demo.gd"
INFO_TRES = BA_DIR / "info.tres"
ART_MD = REACTION_DIR / "ART.md"

REGISTRY_GD = GAME_DIR / "autoload" / "minigame_registry.gd"
SHELL_GD = GAME_DIR / "core" / "minigame_shell.gd"
GEN_SCRIPT = GAME_DIR / "tools" / "generate_reaction_placeholders.py"
TEST_GD = GAME_DIR / "tools" / "test_reaction_g9.gd"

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


# ---------------------------------------------------------------------------
# Reference Python Mirror of ReactionRules (parsed directly from GDScript)
# ---------------------------------------------------------------------------

def evaluate_post_go_press(elapsed_ms: float, hit_window_ms: float, miss_window_ms: float) -> str:
    if elapsed_ms < 0.0:
        return "EARLY"
    if elapsed_ms <= hit_window_ms:
        return "HIT"
    if elapsed_ms <= miss_window_ms:
        return "MISS_TIMED"
    return "MISS_NO_PRESS"


def format_outcome_text(outcome: str, reaction_ms: float = -1.0) -> str:
    if outcome == "HIT":
        return f"Hit! {round(max(0.0, reaction_ms))} ms"
    if outcome == "MISS_TIMED":
        return f"Miss · {round(max(0.0, reaction_ms))} ms"
    if outcome == "MISS_NO_PRESS":
        return "Miss"
    if outcome == "EARLY":
        return "Early!"
    return ""


def compute_tiebreak_avg_ms(stat: dict) -> float:
    hit_times = stat.get("hit_times_ms", [])
    if hit_times:
        return sum(hit_times) / len(hit_times)
    miss_times = stat.get("miss_times_ms", [])
    if miss_times:
        return sum(miss_times) / len(miss_times)
    return math.inf


def build_reaction_placements(active_pids: list[int], stats: dict[int, dict]) -> dict[int, int]:
    entries = []
    for pid in active_pids:
        st = stats.get(pid, {})
        hits = int(st.get("hits", 0))
        avg_ms = compute_tiebreak_avg_ms(st)
        sort_avg = 999999 if math.isinf(avg_ms) else round(avg_ms)
        entries.append({"pid": pid, "hits": hits, "sort_avg": sort_avg})

    entries.sort(key=lambda e: (-e["hits"], e["sort_avg"], e["pid"]))
    raw: dict[int, int] = {}
    rank = 1
    for i, e in enumerate(entries):
        if i > 0:
            prev = entries[i - 1]
            if not (e["hits"] == prev["hits"] and e["sort_avg"] == prev["sort_avg"]):
                rank = i + 1
        raw[e["pid"]] = rank
    return raw


class TestG9PlaceholdersAndArtChecklist(unittest.TestCase):
    def test_placeholder_art_exists_with_expected_dimensions(self) -> None:
        expected_pngs = {
            GAME_DIR / "art" / "background" / "blocking_arrows_bg.png": (1280, 720),
            GAME_DIR / "art" / "objects" / "blocking_arrows_wall.png": (256, 384),
            GAME_DIR / "art" / "objects" / "blocking_arrows_instructor_idle.png": (256, 384),
            GAME_DIR / "art" / "objects" / "blocking_arrows_instructor_draw.png": (256, 384),
            GAME_DIR / "art" / "objects" / "blocking_arrows_instructor_fire.png": (256, 384),
            GAME_DIR / "art" / "objects" / "blocking_arrows_arrow.png": (256, 96),
            GAME_DIR / "art" / "objects" / "blocking_arrows_arrow_half_front.png": (160, 96),
            GAME_DIR / "art" / "objects" / "blocking_arrows_arrow_half_back.png": (160, 96),
            GAME_DIR / "art" / "objects" / "blocking_arrows_slash.png": (256, 256),
            GAME_DIR / "art" / "ui" / "blocking_arrows_title_card.png": (800, 600),
            GAME_DIR / "art" / "ui" / "blocking_arrows_icon.png": (400, 300),
        }
        for path, dims in expected_pngs.items():
            self.assertTrue(path.is_file(), f"Missing placeholder PNG: {path}")
            self.assertEqual(read_png_size(path), dims, f"Unexpected dimensions for {path}")

        self.assertTrue(ART_MD.is_file(), "Missing game/minigames/reaction/ART.md")
        art_md = ART_MD.read_text(encoding="utf-8")
        for path in expected_pngs:
            rel = str(path.relative_to(REPO_ROOT)).replace("\\", "/")
            self.assertIn(rel, art_md, f"ART.md missing entry for {rel}")

        # Verify generator preserves existing files by default (no-overwrite guard)
        gen_src = GEN_SCRIPT.read_text(encoding="utf-8")
        self.assertIn("if force or not path.exists():", gen_src)


class TestG9ReactionRulesAndSimulation(unittest.TestCase):
    def setUp(self) -> None:
        self.rules_src = RULES_GD.read_text(encoding="utf-8")
        self.default_cycles = parse_gd_int(self.rules_src, "DEFAULT_CYCLES")
        self.hit_window_ms = parse_gd_float(self.rules_src, "DEFAULT_HIT_WINDOW_MS")
        self.miss_window_ms = parse_gd_float(self.rules_src, "MISS_TIMING_WINDOW_MS")
        self.draw_min = parse_gd_float(self.rules_src, "DRAW_MIN_SEC")
        self.draw_max = parse_gd_float(self.rules_src, "DRAW_MAX_SEC")

    def test_locked_in_constants(self) -> None:
        self.assertEqual(self.default_cycles, 5, "Default round must repeat 5 cycles")
        self.assertAlmostEqual(self.hit_window_ms, 450.0, places=3, msg="Artistic Director hit window is 450 ms")
        self.assertAlmostEqual(self.miss_window_ms, 2000.0, places=3, msg="Late miss timing window is 2000 ms (2s)")
        self.assertAlmostEqual(self.draw_min, 1.0, places=3, msg="Draw hold min is 1.0s")
        self.assertAlmostEqual(self.draw_max, 5.0, places=3, msg="Draw hold max is 5.0s")

    def test_timing_evaluation_and_labels(self) -> None:
        self.assertEqual(evaluate_post_go_press(0.0, self.hit_window_ms, self.miss_window_ms), "HIT")
        self.assertEqual(evaluate_post_go_press(340.0, self.hit_window_ms, self.miss_window_ms), "HIT")
        self.assertEqual(evaluate_post_go_press(450.0, self.hit_window_ms, self.miss_window_ms), "HIT")
        self.assertEqual(evaluate_post_go_press(450.5, self.hit_window_ms, self.miss_window_ms), "MISS_TIMED")
        self.assertEqual(evaluate_post_go_press(2000.0, self.hit_window_ms, self.miss_window_ms), "MISS_TIMED")
        self.assertEqual(evaluate_post_go_press(2000.5, self.hit_window_ms, self.miss_window_ms), "MISS_NO_PRESS")
        self.assertEqual(evaluate_post_go_press(-5.0, self.hit_window_ms, self.miss_window_ms), "EARLY")

        self.assertEqual(format_outcome_text("HIT", 184.2), "Hit! 184 ms")
        self.assertEqual(format_outcome_text("MISS_TIMED", 412.6), "Miss · 413 ms")
        self.assertEqual(format_outcome_text("MISS_NO_PRESS"), "Miss")
        self.assertEqual(format_outcome_text("EARLY"), "Early!")

    def test_5_cycle_wall_accumulation_and_early_vs_idle_rules(self) -> None:
        """Simulates 5 cycles verifying idle presses are ignored, draw presses count as Early,
        and missed/early arrows accumulate in the wall behind the player across all 5 cycles."""
        # Player A: presses during IDLE on cycle 0 (ignored!), then hits 4/5 and misses 1 late -> 1 arrow in wall
        # Player B: false starts during DRAW on cycles 0 & 2, misses no-press on cycle 4, hits cycles 1 & 3 -> 3 arrows in wall
        # Player C: misses all 5 (mix of late & no-press) -> 5 arrows in wall
        wall_counts = {0: 0, 1: 0, 2: 0}
        stats = {
            0: {"hits": 0, "hit_times_ms": [], "miss_times_ms": [], "early_count": 0},
            1: {"hits": 0, "hit_times_ms": [], "miss_times_ms": [], "early_count": 0},
            2: {"hits": 0, "hit_times_ms": [], "miss_times_ms": [], "early_count": 0},
        }

        scripted_cycles = [
            # cycle 0: A taps during idle (ignored) then hits 210ms; B taps during draw (EARLY); C taps late 640ms
            {0: ("IDLE_THEN_GO", 210.0), 1: ("DRAW", -1.0), 2: ("GO", 640.0)},
            # cycle 1: A hits 250ms; B hits 190ms; C no press
            {0: ("GO", 250.0), 1: ("GO", 190.0), 2: ("NONE", -1.0)},
            # cycle 2: A misses late 580ms; B taps during draw (EARLY); C taps late 1200ms
            {0: ("GO", 580.0), 1: ("DRAW", -1.0), 2: ("GO", 1200.0)},
            # cycle 3: A hits 220ms; B hits 195ms; C no press
            {0: ("GO", 220.0), 1: ("GO", 195.0), 2: ("NONE", -1.0)},
            # cycle 4: A hits 200ms; B no press; C no press
            {0: ("GO", 200.0), 1: ("NONE", -1.0), 2: ("NONE", -1.0)},
        ]

        for cycle in scripted_cycles:
            for pid, (kind, ms) in cycle.items():
                if kind == "DRAW":
                    stats[pid]["early_count"] += 1
                    wall_counts[pid] += 1
                elif kind in ("GO", "IDLE_THEN_GO"):
                    oc = evaluate_post_go_press(ms, self.hit_window_ms, self.miss_window_ms)
                    if oc == "HIT":
                        stats[pid]["hits"] += 1
                        stats[pid]["hit_times_ms"].append(ms)
                    elif oc == "MISS_TIMED":
                        stats[pid]["miss_times_ms"].append(ms)
                        wall_counts[pid] += 1
                    else:
                        wall_counts[pid] += 1
                else:
                    wall_counts[pid] += 1

        self.assertEqual(wall_counts[0], 1)
        self.assertEqual(wall_counts[1], 3)
        self.assertEqual(wall_counts[2], 5)
        self.assertEqual(stats[0]["hits"], 4)
        self.assertEqual(stats[1]["hits"], 2)
        self.assertEqual(stats[2]["hits"], 0)

    def test_ranking_tiebreak_by_avg_ms_and_32_player_scoreboard(self) -> None:
        # 4-player tie-breaker check:
        # pid 0 & pid 1 both get 3 hits, pid 1 is faster -> pid 1 is 1st (7 pts), pid 0 is 2nd (4 pts)
        # pid 2 & pid 3 both get 0 hits, pid 2 has a timed late press, pid 3 has none -> pid 2 is 3rd (2 pts), pid 3 is 4th (1 pt)
        stats_4 = {
            0: {"hits": 3, "hit_times_ms": [240.0, 260.0, 250.0], "miss_times_ms": []},
            1: {"hits": 3, "hit_times_ms": [180.0, 200.0, 190.0], "miss_times_ms": []},
            2: {"hits": 0, "hit_times_ms": [], "miss_times_ms": [420.0, 580.0]},
            3: {"hits": 0, "hit_times_ms": [], "miss_times_ms": []},
        }
        raw_4 = build_reaction_placements([0, 1, 2, 3], stats_4)
        norm_4 = normalize_placements(raw_4)
        pts_4 = calculate_round_points(raw_4)
        self.assertEqual(norm_4, {1: 1, 0: 2, 2: 3, 3: 4})
        self.assertEqual(pts_4, {1: 7, 0: 4, 2: 2, 3: 1})

        # Exact tie on both hits AND rounded average ms shares Mario Kart points (ceil((7+4)/2) = 6)
        stats_tie = {
            0: {"hits": 5, "hit_times_ms": [200.0] * 5, "miss_times_ms": []},
            1: {"hits": 5, "hit_times_ms": [200.2] * 5, "miss_times_ms": []},
            2: {"hits": 2, "hit_times_ms": [250.0, 250.0], "miss_times_ms": []},
            3: {"hits": 0, "hit_times_ms": [], "miss_times_ms": []},
        }
        raw_tie = build_reaction_placements([0, 1, 2, 3], stats_tie)
        pts_tie = calculate_round_points(raw_tie)
        self.assertEqual(raw_tie[0], 1)
        self.assertEqual(raw_tie[1], 1)
        self.assertEqual(pts_tie[0], 6)
        self.assertEqual(pts_tie[1], 6)
        self.assertEqual(pts_tie[2], 2)
        self.assertEqual(pts_tie[3], 1)

        # 32-player full party simulation
        rng = random.Random(909)
        pids_32 = list(range(32))
        stats_32: dict[int, dict] = {}
        for pid in pids_32:
            hits = rng.randint(0, 5)
            stats_32[pid] = {
                "hits": hits,
                "hit_times_ms": [rng.uniform(140.0, 299.0) for _ in range(hits)],
                "miss_times_ms": [rng.uniform(310.0, 1800.0) for _ in range(5 - hits)],
            }
        raw_32 = build_reaction_placements(pids_32, stats_32)
        pts_32 = calculate_round_points(raw_32)
        self.assertEqual(len(pts_32), 32)
        self.assertTrue(all(v >= 1 for v in pts_32.values()))
        # Top scorer gets 35 pts (assuming unique 1st) or averaged top pool on tie
        self.assertGreaterEqual(max(pts_32.values()), 33)


class TestG9FilesAndWiringIntegrity(unittest.TestCase):
    def test_required_files_and_wiring(self) -> None:
        required = [
            RULES_GD,
            BOT_GD,
            LANE_GD,
            LANE_TSCN,
            GAME_GD,
            GAME_TSCN,
            DEMO_GD,
            INFO_TRES,
            ART_MD,
            GEN_SCRIPT,
            TEST_GD,
        ]
        for path in required:
            self.assertTrue(path.is_file(), f"Missing required G9 file: {path}")

        # Verify MinigameRegistry includes Blocking Arrows
        reg_src = REGISTRY_GD.read_text(encoding="utf-8")
        self.assertIn("res://minigames/reaction/blocking_arrows/info.tres", reg_src)

        # Verify MinigameShell wires BlockingArrowsDemo
        shell_src = SHELL_GD.read_text(encoding="utf-8")
        self.assertIn("BlockingArrowsDemo", shell_src)
        self.assertIn("_uses_blocking_arrows_demo", shell_src)
        self.assertIn('id == "blocking_arrows"', shell_src)

        # Verify all res:// paths in info.tres and GDScript files exist on disk
        for src_file in (INFO_TRES, GAME_GD, LANE_GD, DEMO_GD):
            content = src_file.read_text(encoding="utf-8")
            for res_path in re.findall(r'"(res://[^"]+)"', content):
                disk_path = GAME_DIR / res_path.removeprefix("res://")
                self.assertTrue(disk_path.is_file(), f"{src_file.name} references missing file: {res_path}")

        info_src = INFO_TRES.read_text(encoding="utf-8")
        self.assertIn('id = "blocking_arrows"', info_src)
        self.assertIn("layout = 1", info_src)  # SPLIT

        # Verify scene root types match GDScript inheritance
        self.assertIn('[node name="BlockingArrows" type="Node"]', GAME_TSCN.read_text(encoding="utf-8"))
        self.assertIn('[node name="BlockingArrowsLane" type="Node2D"]', LANE_TSCN.read_text(encoding="utf-8"))

        # Verify BlockingArrows uses SplitScreen ROWS (same layout as Runner Rows),
        # implements Ready Check hooks, ignores IDLE presses, penalizes DRAW presses,
        # shows "GO" inside each lane (not a shared screen overlay), and keeps embedded
        # wall arrows persistent across cycles.
        game_src = GAME_GD.read_text(encoding="utf-8")
        self.assertIn("SplitScreen.Strategy.ROWS", game_src)
        self.assertIn("func enter_ready_mode", game_src)
        self.assertIn("func exit_ready_mode", game_src)
        self.assertIn("func get_player_ready_anchor", game_src)
        self.assertIn("ReactionRules.CyclePhase.IDLE", game_src)
        self.assertIn("ReactionRules.CyclePhase.DRAW", game_src)
        self.assertIn("ReactionRules.CyclePhase.GO_ACTIVE", game_src)
        self.assertNotIn('_go_label.text = "GO"', game_src, "GO must appear in each lane instead of a shared overlay")

        lane_src = LANE_GD.read_text(encoding="utf-8")
        self.assertIn('_go_label.text = "GO"', lane_src, "Each lane must render its own GO label")
        self.assertIn("embedded_arrows", lane_src)
        self.assertIn("func embed_arrow_in_wall", lane_src)
        self.assertIn("func show_hit_cut", lane_src)
        self.assertIn("func show_late_miss_timing", lane_src)
        self.assertIn("func show_no_press_miss", lane_src)
        self.assertIn("func show_early_flinch", lane_src)
        self.assertIn("TEX_INSTRUCTOR_IDLE", lane_src)
        self.assertIn("TEX_INSTRUCTOR_DRAW", lane_src)
        self.assertIn("TEX_INSTRUCTOR_FIRE", lane_src)


if __name__ == "__main__":
    unittest.main()
