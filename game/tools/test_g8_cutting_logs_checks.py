"""Automated verification checks for Milestone G8 (Core Rhythm Engine + Cutting Logs + Pod SplitScreen).

Run with:
    python3 -m unittest game/tools/test_g8_cutting_logs_checks.py -v
"""

from __future__ import annotations

import math
import pathlib
import random
import re
import struct
import tempfile
import unittest
import xml.etree.ElementTree as ET

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
GAME_DIR = REPO_ROOT / "game"

RHYTHM_DIR = GAME_DIR / "minigames" / "rhythm"
TRACK_GD = RHYTHM_DIR / "shared" / "rhythm_track.gd"
CLOCK_GD = RHYTHM_DIR / "shared" / "rhythm_clock.gd"
JUDGE_GD = RHYTHM_DIR / "shared" / "rhythm_judge.gd"
CHART_GD = RHYTHM_DIR / "shared" / "rhythm_chart.gd"
BOT_GD = RHYTHM_DIR / "shared" / "rhythm_bot.gd"

CUTTING_DIR = RHYTHM_DIR / "cutting_logs"
POD_GD = CUTTING_DIR / "cutting_logs_pod.gd"
POD_TSCN = CUTTING_DIR / "cutting_logs_pod.tscn"
LOGS_DEMO_GD = CUTTING_DIR / "cutting_logs_demo.gd"
GAME_GD = CUTTING_DIR / "cutting_logs.gd"
GAME_TSCN = CUTTING_DIR / "cutting_logs.tscn"
INFO_TRES = CUTTING_DIR / "info.tres"
TRACK_TRES = CUTTING_DIR / "default_track.tres"

QI_DIR = RHYTHM_DIR / "cultivating_qi"
QI_STAGE_GD = QI_DIR / "cultivating_qi_stage.gd"
QI_DEMO_GD = QI_DIR / "cultivating_qi_demo.gd"
QI_GAME_GD = QI_DIR / "cultivating_qi.gd"
QI_GAME_TSCN = QI_DIR / "cultivating_qi.tscn"
QI_INFO_TRES = QI_DIR / "info.tres"
QI_TRACK_TRES = QI_DIR / "default_track.tres"
SIT_TEMPLATE_SVG = GAME_DIR / "art" / "templates" / "template_character_sit_512.svg"
ART_MD = RHYTHM_DIR / "ART.md"

SPLIT_GD = GAME_DIR / "core" / "split_screen.gd"
REGISTRY_GD = GAME_DIR / "autoload" / "minigame_registry.gd"
PLACEHOLDER_GEN_PY = GAME_DIR / "tools" / "generate_rhythm_placeholders.py"
TEST_RHYTHM_GD = GAME_DIR / "tools" / "test_rhythm_g8.gd"

from game.tools.test_g5_checks import calculate_round_points, normalize_placements
from game.tools.split_svg_layers import split_svg_layers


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
# Reference Python Mirrors of RhythmTrack, RhythmJudge, RhythmChart, Arc & Ranking
# ---------------------------------------------------------------------------

class SimRhythmTrack:
    def __init__(
        self,
        bpm: float = 112.0,
        first_beat_offset_sec: float = 0.0,
        tempo_changes: list[tuple[float, float]] | None = None,
    ) -> None:
        self.bpm = max(40.0, bpm)
        self.first_beat_offset_sec = first_beat_offset_sec
        self.tempo_changes = sorted(
            [(b, max(40.0, tb)) for b, tb in (tempo_changes or []) if b > 0.0],
            key=lambda x: x[0],
        )

    def _segments(self) -> list[tuple[float, float]]:
        return [(0.0, self.bpm)] + self.tempo_changes

    def beat_to_sec(self, beat: float) -> float:
        segs = self._segments()
        if beat <= 0.0:
            return self.first_beat_offset_sec + beat * (60.0 / segs[0][1])
        sec = self.first_beat_offset_sec
        for i, (cb, cbpm) in enumerate(segs):
            nb = segs[i + 1][0] if i + 1 < len(segs) else math.inf
            if beat <= nb:
                return sec + (beat - cb) * (60.0 / cbpm)
            sec += (nb - cb) * (60.0 / cbpm)
        return sec

    def sec_to_beat(self, sec: float) -> float:
        segs = self._segments()
        rel = sec - self.first_beat_offset_sec
        if rel <= 0.0:
            return rel * (segs[0][1] / 60.0)
        acc = 0.0
        for i, (cb, cbpm) in enumerate(segs):
            spb = 60.0 / cbpm
            if i + 1 < len(segs):
                nb = segs[i + 1][0]
                dur = (nb - cb) * spb
                if rel <= acc + dur:
                    return cb + (rel - acc) / spb
                acc += dur
            else:
                return cb + (rel - acc) / spb
        return 0.0


ALL_PATTERNS = ("ALL", "1 2 3 4", "4 3 2 1", "1 1 3 3", "3 3 1 1", "1 3 1 3", "3 1 3 1")


def pattern_offsets(pat: str) -> list[float]:
    if pat == "ALL":
        return [0.0, 0.0, 0.0, 0.0]
    if pat == "1 2 3 4":
        return [0.0, 1.0, 2.0, 3.0]
    if pat == "4 3 2 1":
        return [3.0, 2.0, 1.0, 0.0]
    if pat == "1 1 3 3":
        return [0.0, 0.0, 2.0, 2.0]
    if pat == "3 3 1 1":
        return [2.0, 2.0, 0.0, 0.0]
    if pat == "1 3 1 3":
        return [0.0, 2.0, 0.0, 2.0]
    if pat == "3 1 3 1":
        return [2.0, 0.0, 2.0, 0.0]
    raise ValueError(f"Unknown pattern {pat}")


def generate_sim_chart(seed: int, total_beats: float, wait_beats: float = 8.0, travel_beats: float = 4.0) -> dict:
    rng = random.Random(seed)
    wait_b = max(4.0, math.ceil(wait_beats / 4.0) * 4.0)
    trav_b = max(4.0, round(travel_beats / 4.0) * 4.0)
    first_hit = wait_b + trav_b
    end_hit = max(first_hit + 8.0, math.floor((total_beats - 1.0) / 4.0) * 4.0)
    playable_measures = max(4, int(math.floor((end_hit - first_hit) / 4.0)))
    relaxed_waves = 2 if playable_measures <= 12 else 4

    wave_plan: list[dict] = []
    cur_measure_beat = first_hit
    wave_idx = 0
    last_pat = None

    while cur_measure_beat + 3.0 <= end_hit:
        if wave_idx < len(ALL_PATTERNS):
            pat = ALL_PATTERNS[wave_idx]
        else:
            weights = [
                (16.0 if p in ("ALL", "1 2 3 4", "4 3 2 1") else 14.0) * (0.30 if p == last_pat else 1.0)
                for p in ALL_PATTERNS
            ]
            pat = rng.choices(ALL_PATTERNS, weights=weights, k=1)[0]
        last_pat = pat
        wave_plan.append({
            "wave": wave_idx,
            "start": cur_measure_beat,
            "pattern": pat,
            "offsets": pattern_offsets(pat),
        })
        step_m = 2.0 if wave_idx < relaxed_waves else 1.0
        cur_measure_beat += step_m * 4.0
        wave_idx += 1

    bomb_masks = [[False, False, False, False] for _ in wave_plan]
    eligible = list(range(2, len(wave_plan)))
    full_used: set[int] = set()
    if len(eligible) >= 3:
        idx0 = eligible[min(1, len(eligible) - 1)]
        bomb_masks[idx0] = [True, True, True, True]
        full_used.add(idx0)
    if len(eligible) >= 10:
        idx1 = eligible[int(len(eligible) * 0.68)]
        if idx1 not in full_used and (idx1 - 1) not in full_used:
            bomb_masks[idx1] = [True, True, True, True]
            full_used.add(idx1)

    single_cands = [i for i in eligible if i not in full_used]
    num_cycles = int(math.floor(len(single_cands) * 0.45 / 4.0))
    if num_cycles == 0 and len(single_cands) >= 4:
        num_cycles = 1
    chosen = sorted(rng.sample(single_cands, num_cycles * 4))
    for c in range(num_cycles):
        perm = [0, 1, 2, 3]
        rng.shuffle(perm)
        for k in range(4):
            bomb_masks[chosen[c * 4 + k]][perm[k]] = True

    notes = []
    nid = 0
    for i, wp in enumerate(wave_plan):
        for lane in range(4):
            hb = wp["start"] + wp["offsets"][lane]
            notes.append({
                "id": nid,
                "lane": lane,
                "hit_beat": hb,
                "spawn_beat": hb - trav_b,
                "kind": "BOMB" if bomb_masks[i][lane] else "LOG",
                "pattern": wp["pattern"],
            })
            nid += 1
    return {"notes": notes, "patterns": {wp["pattern"] for wp in wave_plan}}


def evaluate_throw_arc(start: tuple[float, float], target: tuple[float, float], u: float, arc_h: float) -> tuple[float, float]:
    bx = start[0] + (target[0] - start[0]) * u
    by = start[1] + (target[1] - start[1]) * u
    lift = -4.0 * arc_h * u * (1.0 - u)
    return (bx, by + lift)


def build_cutting_logs_results(stats: list[dict]) -> dict[int, int]:
    ordered = sorted(stats, key=lambda s: (-s["score"], s["pid"]))
    placements: dict[int, int] = {}
    rank = 1
    for i, st in enumerate(ordered):
        if i > 0 and st["score"] < ordered[i - 1]["score"]:
            rank = i + 1
        placements[st["pid"]] = rank
    return placements


class TestG8PlaceholdersAndArtDoc(unittest.TestCase):
    def test_all_cutting_logs_placeholders_exist_with_expected_sizes(self) -> None:
        expected_pngs = {
            GAME_DIR / "art" / "background" / "cutting_logs_bg.png": (1280, 720),
            GAME_DIR / "art" / "objects" / "cutting_logs_lane.png": (1024, 160),
            GAME_DIR / "art" / "objects" / "cutting_logs_block.png": (256, 256),
            GAME_DIR / "art" / "objects" / "cutting_logs_hit_zone.png": (256, 256),
            GAME_DIR / "art" / "objects" / "cutting_logs_log.png": (256, 160),
            GAME_DIR / "art" / "objects" / "cutting_logs_log_half.png": (160, 160),
            GAME_DIR / "art" / "objects" / "cutting_logs_bomb.png": (256, 256),
            GAME_DIR / "art" / "objects" / "cutting_logs_explosion.png": (320, 320),
            GAME_DIR / "art" / "objects" / "cutting_logs_slash.png": (256, 256),
            GAME_DIR / "art" / "objects" / "cutting_logs_npc_idle.png": (256, 384),
            GAME_DIR / "art" / "objects" / "cutting_logs_npc_throw.png": (256, 384),
            GAME_DIR / "art" / "ui" / "cutting_logs_title_card.png": (800, 600),
            GAME_DIR / "art" / "ui" / "cutting_logs_icon.png": (400, 300),
            GAME_DIR / "art" / "ui" / "cutting_logs_center_art.png": (1280, 720),
            GAME_DIR / "art" / "background" / "cultivating_qi_bg.png": (1920, 1080),
            GAME_DIR / "art" / "objects" / "cultivating_qi_stage.png": (1024, 320),
            GAME_DIR / "art" / "objects" / "cultivating_qi_master.png": (256, 256),
            GAME_DIR / "art" / "objects" / "cultivating_qi_mat.png": (256, 160),
            GAME_DIR / "art" / "objects" / "cultivating_qi_ring.png": (256, 256),
            GAME_DIR / "art" / "objects" / "cultivating_qi_swirl.png": (160, 160),
            GAME_DIR / "art" / "objects" / "cultivating_qi_grimace.png": (160, 160),
            GAME_DIR / "art" / "ui" / "cultivating_qi_title_card.png": (800, 600),
            GAME_DIR / "art" / "ui" / "cultivating_qi_icon.png": (400, 300),
        }
        for path, dims in expected_pngs.items():
            self.assertTrue(path.is_file(), f"Missing Cutting Logs placeholder PNG: {path}")
            self.assertEqual(read_png_size(path), dims, f"Unexpected dimensions for {path}")

        self.assertTrue(ART_MD.is_file(), "Missing game/minigames/rhythm/ART.md")
        art_md = ART_MD.read_text(encoding="utf-8")
        for path in expected_pngs:
            rel = str(path.relative_to(REPO_ROOT)).replace("\\", "/")
            self.assertIn(rel, art_md, f"ART.md missing entry for {rel}")


class TestG8CoreRhythmEngine(unittest.TestCase):
    def setUp(self) -> None:
        self.judge_src = JUDGE_GD.read_text(encoding="utf-8")
        self.perf_w = parse_gd_float(self.judge_src, "PERFECT_WINDOW_SEC")
        self.good_w = parse_gd_float(self.judge_src, "GOOD_WINDOW_SEC")
        self.bad_w = parse_gd_float(self.judge_src, "BAD_WINDOW_SEC")
        self.bomb_w = parse_gd_float(self.judge_src, "BOMB_HIT_WINDOW_SEC")

    def test_track_adapts_to_any_bpm_and_tempo_changes(self) -> None:
        # Constant BPM + first_beat_offset_sec across 85, 112, 128, 160 BPM
        for bpm in (85.0, 112.0, 128.0, 160.0):
            tr = SimRhythmTrack(bpm=bpm, first_beat_offset_sec=0.35)
            for b in (0.0, 1.0, 4.5, 16.0, 64.0):
                s = tr.beat_to_sec(b)
                self.assertAlmostEqual(s, 0.35 + b * (60.0 / bpm), places=6)
                self.assertAlmostEqual(tr.sec_to_beat(s), b, places=6)

        # Mid-song tempo shift (100 BPM -> 150 BPM at beat 8)
        tvar = SimRhythmTrack(bpm=100.0, first_beat_offset_sec=0.2, tempo_changes=[(8.0, 150.0)])
        self.assertAlmostEqual(tvar.beat_to_sec(8.0), 5.0, places=6)
        self.assertAlmostEqual(tvar.beat_to_sec(16.0), 8.2, places=6)
        self.assertAlmostEqual(tvar.sec_to_beat(8.2), 16.0, places=6)

    def test_judge_windows_and_bomb_penalty(self) -> None:
        self.assertLess(self.perf_w, self.good_w)
        self.assertLess(self.good_w, self.bad_w)
        self.assertGreater(self.bomb_w, 0.08)
        self.assertEqual(parse_gd_int(self.judge_src, "POINTS_PERFECT"), 3)
        self.assertEqual(parse_gd_int(self.judge_src, "POINTS_GOOD"), 2)
        self.assertEqual(parse_gd_int(self.judge_src, "POINTS_BAD"), 1)
        self.assertEqual(parse_gd_int(self.judge_src, "POINTS_MISS"), 0)
        self.assertEqual(parse_gd_int(self.judge_src, "POINTS_BOMB_HIT"), -1)

    def test_chart_determinism_all_patterns_and_exact_lane_fairness(self) -> None:
        c1 = generate_sim_chart(seed=2027, total_beats=100.0)
        c2 = generate_sim_chart(seed=2027, total_beats=100.0)
        self.assertEqual(c1["notes"], c2["notes"], "Same seed must produce identical chart across all pods")
        self.assertEqual(c1["patterns"], set(ALL_PATTERNS), "All 7 4/4 patterns must appear in a full round")

        # Verify 8-beat wait before first throw, 4-beat travel, integer 4/4 alignment, and cross-lane fairness
        for seed, beats in ((42, 60.0), (2027, 100.0), (9999, 132.0)):
            ch = generate_sim_chart(seed=seed, total_beats=beats)
            logs_per_lane = [0, 0, 0, 0]
            bombs_per_lane = [0, 0, 0, 0]
            min_spawn = min(n["spawn_beat"] for n in ch["notes"])
            self.assertGreaterEqual(min_spawn, 8.0, "Must wait at least 8 beats before throwing the first log")
            for n in ch["notes"]:
                if n["kind"] == "BOMB":
                    bombs_per_lane[n["lane"]] += 1
                else:
                    logs_per_lane[n["lane"]] += 1
                self.assertAlmostEqual(n["hit_beat"] - n["spawn_beat"], 4.0, places=6)
                self.assertAlmostEqual(n["hit_beat"], round(n["hit_beat"]), places=6, msg="Every hit must land on an integer 4/4 beat")
                beat_in_bar = int(round(n["hit_beat"])) % 4
                expected_beat_in_bar = int(pattern_offsets(n["pattern"])[n["lane"]])
                self.assertEqual(beat_in_bar, expected_beat_in_bar, f"Pattern {n['pattern']} lane {n['lane']} off-beat")
            self.assertGreater(logs_per_lane[0], 0)
            self.assertGreater(bombs_per_lane[0], 0)
            self.assertEqual(len(set(logs_per_lane)), 1, f"Unequal logs across lanes: {logs_per_lane}")
            self.assertEqual(len(set(bombs_per_lane)), 1, f"Unequal bombs across lanes: {bombs_per_lane}")

    def test_parabolic_throw_arc_hits_endpoints_and_apex(self) -> None:
        start = (265.0, -8.0)
        target = (-195.0, 62.0)
        arc_h = 64.0
        self.assertEqual(evaluate_throw_arc(start, target, 0.0, arc_h), start)
        self.assertEqual(evaluate_throw_arc(start, target, 1.0, arc_h), target)
        mid = evaluate_throw_arc(start, target, 0.5, arc_h)
        self.assertAlmostEqual(mid[0], (start[0] + target[0]) * 0.5, places=5)
        self.assertAlmostEqual(mid[1], (start[1] + target[1]) * 0.5 - arc_h, places=5)


class TestG8IndividualScoringAndWiring(unittest.TestCase):
    def test_individual_scoring_ties_and_mario_kart_points(self) -> None:
        # 8 players across 2 pods, with a tie for 2nd and a negative bomb score at the bottom
        stats = [
            {"pid": 0, "score": 52},
            {"pid": 1, "score": 44},
            {"pid": 2, "score": 44},
            {"pid": 3, "score": 39},
            {"pid": 4, "score": 31},
            {"pid": 5, "score": 25},
            {"pid": 6, "score": 10},
            {"pid": 7, "score": -2},
        ]
        raw = build_cutting_logs_results(stats)
        norm = normalize_placements(raw)
        pts = calculate_round_points(raw)

        self.assertEqual(norm[0], 1)
        self.assertEqual(pts[0], 11)  # 1st in N=8 -> 11 pts
        self.assertEqual(norm[1], 2)
        self.assertEqual(norm[2], 2)
        # Tied 2nd & 3rd in N=8 share (8 + 6) / 2 = 7 pts each
        self.assertEqual(pts[1], 7)
        self.assertEqual(pts[2], 7)
        self.assertEqual(norm[3], 4)
        self.assertEqual(norm[7], 8)
        self.assertEqual(pts[7], 1)

    def test_required_files_scenes_and_wiring(self) -> None:
        required = [
            TRACK_GD,
            CLOCK_GD,
            JUDGE_GD,
            CHART_GD,
            BOT_GD,
            POD_GD,
            POD_TSCN,
            LOGS_DEMO_GD,
            GAME_GD,
            GAME_TSCN,
            INFO_TRES,
            TRACK_TRES,
            QI_STAGE_GD,
            QI_DEMO_GD,
            QI_GAME_GD,
            QI_GAME_TSCN,
            QI_INFO_TRES,
            QI_TRACK_TRES,
            SIT_TEMPLATE_SVG,
            ART_MD,
            PLACEHOLDER_GEN_PY,
            TEST_RHYTHM_GD,
        ]
        for path in required:
            self.assertTrue(path.is_file(), f"Missing required G8 file: {path}")

        # MinigameRegistry lists both Cutting Logs and Cultivating Qi
        reg_src = REGISTRY_GD.read_text(encoding="utf-8")
        self.assertIn("res://minigames/rhythm/cutting_logs/info.tres", reg_src)
        self.assertIn("res://minigames/rhythm/cultivating_qi/info.tres", reg_src)

        # Every res:// path inside both info.tres files exists on disk
        for info_file, expected_id in ((INFO_TRES, "cutting_logs"), (QI_INFO_TRES, "cultivating_qi")):
            info_src = info_file.read_text(encoding="utf-8")
            for res_path in re.findall(r'"(res://[^"]+)"', info_src):
                disk_path = GAME_DIR / res_path.removeprefix("res://")
                self.assertTrue(disk_path.is_file(), f"{info_file} references missing file: {res_path}")
            self.assertIn(f'id = "{expected_id}"', info_src)
            self.assertIn("needs_full_pods = false", info_src)

        # Scene root node types match script inheritance
        self.assertIn('[node name="CuttingLogs" type="Node"]', GAME_TSCN.read_text(encoding="utf-8"))
        self.assertIn('[node name="CuttingLogsPod" type="Node2D"]', POD_TSCN.read_text(encoding="utf-8"))
        self.assertIn('[node name="CultivatingQi" type="Node"]', QI_GAME_TSCN.read_text(encoding="utf-8"))

        # SplitScreen exposes pod sub-window API, centered leftover layout, and centered hat badge
        split_src = SPLIT_GD.read_text(encoding="utf-8")
        for sym in (
            "func setup_pod_split_screen",
            "static func group_players_by_pod",
            "static func _pick_center_leftover_indices",
            "static func _get_centered_hat_texture",
            "func set_leftover_texture",
            "func get_pod_node",
            "func get_all_pod_nodes",
            "func pod_world_to_screen",
        ):
            self.assertIn(sym, split_src, f"SplitScreen missing {sym}")

        # CuttingLogs wires live Ready Check, pod split screen, center art, shared RhythmClock/Chart, and RhythmBot
        game_src = GAME_GD.read_text(encoding="utf-8")
        for sym in (
            "setup_pod_split_screen",
            "set_leftover_texture",
            "cutting_logs_center_art.png",
            "RhythmTrack",
            "RhythmClock",
            "RhythmChart.generate_cutting_logs_chart",
            "RhythmBot",
            "func enter_ready_mode",
            "func exit_ready_mode",
            "func handles_ready_audio",
            "func get_player_ready_anchor",
        ):
            self.assertIn(sym, game_src, f"CuttingLogs missing {sym}")

        # CuttingLogsPod draws untinted lanes, player-colored logs/arcs, bombs, NPC thrower,
        # and avoids slow per-frame draw_string_outline calls in _draw()
        pod_src = POD_GD.read_text(encoding="utf-8")
        for sym in (
            "static func evaluate_throw_arc",
            "TEX_NPC_IDLE",
            "TEX_NPC_THROW",
            "TEX_LOG",
            "TEX_BOMB",
            "_draw_throw_arcs",
            "_make_cached_label",
            "draw_texture_rect(TEX_LANE, strip_rect, false, Color.WHITE)",
            "get_player_ready_anchor_world",
        ):
            self.assertIn(sym, pod_src, f"CuttingLogsPod missing {sym}")
        self.assertNotIn("draw_string_outline(", pod_src, "Avoid slow draw_string_outline in _draw()")
        self.assertNotIn("draw_string(", pod_src, "Use cached Label nodes instead of draw_string in _draw()")
        self.assertNotIn("Sfx.play_note(", pod_src, "Do not play per-player musical notes on button press in rhythm games")

        # Verify 8-beat wait and exact reworked 4/4 pattern constants in RhythmChart
        chart_src = CHART_GD.read_text(encoding="utf-8")
        self.assertEqual(parse_gd_float(chart_src, "DEFAULT_WAIT_BEATS"), 8.0)
        self.assertEqual(parse_gd_float(chart_src, "DEFAULT_TRAVEL_BEATS"), 4.0)
        for pat_str in ("1 2 3 4", "4 3 2 1", "1 1 3 3", "3 3 1 1", "1 3 1 3", "3 1 3 1"):
            self.assertIn(f'"{pat_str}"', chart_src, f"RhythmChart missing pattern {pat_str}")

    def test_center_leftover_places_empty_cell_in_middle_for_8_pods(self) -> None:
        # Mirror SplitScreen._pick_center_leftover_indices for 3x3 (8 pods -> 1 leftover at (1,1))
        rows, cols, count = 3, 3, 1
        center_r, center_c = (rows - 1) * 0.5, (cols - 1) * 0.5
        cands = [
            ((r - center_r) ** 2 + (c - center_c) ** 2, -r, -c, r * cols + c)
            for r in range(rows)
            for c in range(cols)
        ]
        cands.sort()
        leftovers = sorted(x[3] for x in cands[:count])
        self.assertEqual(leftovers, [4], "8-pod 3x3 grid must place the empty cell at center index 4 = (1,1)")


class TestG8SplitSvgLayersTool(unittest.TestCase):
    def test_affinity_single_artboard_guides_shared_base_and_defs(self) -> None:
        sample_svg = """<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<svg width="100%" height="100%" viewBox="0 0 512 512" version="1.1"
     xmlns="http://www.w3.org/2000/svg"
     xmlns:affinity="https://www.affinity.studio/"
     style="fill-rule:evenodd;clip-rule:evenodd;">
  <defs>
    <linearGradient id="qiGrad"><stop offset="0%" stop-color="#fff"/><stop offset="100%" stop-color="#ccc"/></linearGradient>
  </defs>
  <rect id="Artboard1" x="0" y="0" width="512" height="512" style="fill:none;"/>
  <g id="Artboard11" affinity:id="Artboard1" transform="translate(2,0)">
    <g id="_Guides"><rect x="0" y="0" width="512" height="512" fill="#f5f3ee"/></g>
    <g id="HiddenFrame" style="display:none"><circle cx="10" cy="10" r="5"/></g>
    <g id="BaseLayer" affinity:id="+Base"><ellipse cx="256" cy="440" rx="80" ry="20"/></g>
    <g id="Blob-Sit-01" affinity:id="Blob Sit 01"><circle cx="256" cy="300" r="80" fill="url(#qiGrad)"/></g>
    <g id="Blob-Sit-02" affinity:id="Blob Sit 02"><circle cx="256" cy="296" r="82" fill="url(#qiGrad)"/></g>
  </g>
</svg>
"""
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = pathlib.Path(tmp)
            src = tmp_dir / "sit_frames.svg"
            out_dir = tmp_dir / "out"
            src.write_text(sample_svg, encoding="utf-8")

            res = split_svg_layers(src, out_dir)
            written_names = [p.name for p in res.written]
            self.assertEqual(written_names, ["blob_sit_01.svg", "blob_sit_02.svg"])
            self.assertEqual(res.shared_layers, ["+Base"])
            self.assertIn("_Guides", res.skipped_layers)
            self.assertTrue(any("HiddenFrame" in s for s in res.skipped_layers))

            # Verify exported XML converts width="100%" -> numeric 512, preserves viewBox, <defs>, artboard transform, +Base
            f1 = (out_dir / "blob_sit_01.svg").read_text(encoding="utf-8")
            root1 = ET.fromstring(f1)
            self.assertEqual(root1.attrib.get("width"), "512")
            self.assertEqual(root1.attrib.get("height"), "512")
            self.assertEqual(root1.attrib.get("viewBox"), "0 0 512 512")
            self.assertIn("qiGrad", f1)
            self.assertIn('transform="translate(2,0)"', f1)
            self.assertIn("BaseLayer", f1)
            self.assertIn("Blob-Sit-01", f1)
            self.assertNotIn("Blob-Sit-02", f1)
            self.assertNotIn("_Guides", f1)

            # Verify --size 256 rescales cleanly to 256x256 viewBox
            scaled_dir = tmp_dir / "scaled"
            split_svg_layers(src, scaled_dir, size="256")
            f1_scaled = (scaled_dir / "blob_sit_01.svg").read_text(encoding="utf-8")
            root_s = ET.fromstring(f1_scaled)
            self.assertEqual(root_s.attrib.get("width"), "256")
            self.assertEqual(root_s.attrib.get("height"), "256")
            self.assertEqual(root_s.attrib.get("viewBox"), "0 0 256 256")
            self.assertIn("scale(0.5)", f1_scaled)

    def test_multi_artboard_crop_and_sequence_and_no_overwrite(self) -> None:
        multi_svg = """<?xml version="1.0" encoding="UTF-8"?>
<svg width="600" height="256" viewBox="0 0 600 256" xmlns="http://www.w3.org/2000/svg" xmlns:serif="http://www.serif.com/">
  <rect id="hat_crown" x="0" y="0" width="256" height="256" style="fill:none;"/>
  <g id="hat_crown1" serif:id="hat_crown"><circle cx="128" cy="128" r="50"/></g>
  <rect id="hat_wizard" x="300" y="0" width="256" height="256" style="fill:none;"/>
  <g id="hat_wizard1" serif:id="hat_wizard"><circle cx="428" cy="128" r="50"/></g>
</svg>
"""
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = pathlib.Path(tmp)
            src = tmp_dir / "hats.svg"
            out_dir = tmp_dir / "hats_out"
            src.write_text(multi_svg, encoding="utf-8")

            res = split_svg_layers(src, out_dir)
            self.assertEqual([p.name for p in res.written], ["hat_crown.svg", "hat_wizard.svg"])
            wiz_txt = (out_dir / "hat_wizard.svg").read_text(encoding="utf-8")
            wiz_root = ET.fromstring(wiz_txt)
            # Multi-artboard origin (300, 0) normalized cleanly to viewBox="0 0 256 256" + translate(-300,0)
            self.assertEqual(wiz_root.attrib.get("viewBox"), "0 0 256 256")
            self.assertEqual(wiz_root.attrib.get("width"), "256")
            self.assertEqual(wiz_root.attrib.get("height"), "256")
            self.assertIn("translate(-300,0)", wiz_txt)

            # --no-overwrite preserves existing files
            res2 = split_svg_layers(src, out_dir, overwrite=False)
            self.assertEqual(len(res2.written), 0)
            self.assertEqual(len(res2.skipped_existing), 2)

            # --sequence numbers sequentially
            seq_dir = tmp_dir / "seq_out"
            res3 = split_svg_layers(src, seq_dir, sequence="hat_item_")
            self.assertEqual([p.name for p in res3.written], ["hat_item_01.svg", "hat_item_02.svg"])

    def test_template_sit_svg_skips_guides_in_dry_run(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            res = split_svg_layers(SIT_TEMPLATE_SVG, pathlib.Path(tmp), dry_run=True)
            self.assertIn("_Guides", res.skipped_layers)
            self.assertEqual([p.name for p in res.written], ["frame1.svg"])

    def test_cultivating_qi_seating_layout_scales_1_to_32_players(self) -> None:
        # Mirror CultivatingQiStage.compute_seat_layout across 1, 4, 8, 16, 20, 32 players
        area_x, area_y, area_w, area_h = 56.0, 336.0, 1808.0, 712.0
        for n in (1, 4, 8, 16, 20, 32):
            if n <= 4:
                cols, rows = n, 1
            elif n <= 8:
                cols, rows = 4, 2
            elif n <= 16:
                cols, rows = 8, 2
            elif n <= 24:
                cols, rows = 8, 3
            else:
                cols, rows = 8, max(4, math.ceil(n / 8.0))
            cell_w = area_w / cols
            cell_h = area_h / rows
            self.assertGreaterEqual(min(cell_w, cell_h), 175.0, f"Seats too small at {n} players: {cell_w}x{cell_h}")
            self.assertGreaterEqual(cols * rows, n)

        # CultivatingQi & CultivatingQiStage: 30s break, downbeat-only, early 4-beat circle, dantian alignment
        self.assertIn("round_seconds = 30.0", QI_INFO_TRES.read_text(encoding="utf-8"))
        sit_svg = SIT_TEMPLATE_SVG.read_text(encoding="utf-8")
        self.assertIn('viewBox="0 0 512 512"', sit_svg)
        self.assertIn('cx="256" cy="352"', sit_svg)

        qi_game_src = QI_GAME_GD.read_text(encoding="utf-8")
        self.assertGreaterEqual(parse_gd_float(qi_game_src, "DEFAULT_ROUND_SECONDS"), 25.0)
        self.assertEqual(parse_gd_float(qi_game_src, "DEFAULT_TRAVEL_BEATS"), 4.0)
        shell_src = (GAME_DIR / "core" / "minigame_shell.gd").read_text(encoding="utf-8")
        self.assertIn("CuttingLogsDemo", shell_src, "MinigameShell must mount CuttingLogsDemo on title screen")
        self.assertIn("CultivatingQiDemo", shell_src, "MinigameShell must mount CultivatingQiDemo on title screen")
        for sym in (
            "RhythmChart.generate_cultivating_qi_chart",
            "CultivatingQiStage",
            "RhythmClock",
            "RhythmBot",
            "func enter_ready_mode",
            "func exit_ready_mode",
            "func handles_ready_audio",
            "func get_player_ready_anchor",
        ):
            self.assertIn(sym, qi_game_src, f"CultivatingQi missing {sym}")

        qi_stage_src = QI_STAGE_GD.read_text(encoding="utf-8")
        self.assertEqual(parse_gd_float(qi_stage_src, "DANTIAN_SVG_Y"), 352.0)
        for sym in (
            "static func compute_seat_layout",
            "static func evaluate_ring_radius",
            "dantian_pos",
            "TEX_STAGE",
            "TEX_MASTER",
            "TEX_MAT",
            "TEX_RING",
            "TEX_SWIRL",
            "TEX_GRIMACE",
            "_draw_foreground_fx",
            "_make_cached_label",
        ):
            self.assertIn(sym, qi_stage_src, f"CultivatingQiStage missing {sym}")
        self.assertNotIn("draw_string_outline(", qi_stage_src, "Avoid slow draw_string_outline in CultivatingQiStage")
        self.assertNotIn("draw_string(", qi_stage_src, "Use cached Label nodes instead of draw_string in CultivatingQiStage")
        self.assertNotIn("Sfx.play_note(", qi_stage_src, "Do not play per-player musical notes during Cultivating Qi gameplay")

        # Guard against invalid Godot 4 typed array casts (`as Array[...]`) across all G8 scripts
        for gd_path in (TRACK_GD, CLOCK_GD, JUDGE_GD, CHART_GD, BOT_GD, POD_GD, LOGS_DEMO_GD, GAME_GD, QI_STAGE_GD, QI_DEMO_GD, QI_GAME_GD, TEST_RHYTHM_GD, SPLIT_GD):
            self.assertNotIn("as Array[", gd_path.read_text(encoding="utf-8"), f"Invalid Godot 4 typed array cast in {gd_path}")

        # RhythmClock supports real AudioStream playback sync + AudioServer latency compensation
        clock_src = CLOCK_GD.read_text(encoding="utf-8")
        for sym in (
            "AudioStreamPlayer",
            "AudioServer.get_time_since_last_mix()",
            "AudioServer.get_output_latency()",
            "audio_latency_offset_sec",
        ):
            self.assertIn(sym, clock_src, f"RhythmClock missing {sym}")


if __name__ == "__main__":
    unittest.main()
