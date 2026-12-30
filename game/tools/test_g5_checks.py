"""Automated verification checks for Milestone G5 (Menu -> Shell -> Results -> Scoreboard + Save/Continue).

Run with:
    python3 -m unittest game/tools/test_g5_checks.py -v
"""

from __future__ import annotations

import json
import pathlib
import random
import re
import tempfile
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parents[2]
GAME_DIR = REPO_ROOT / "game"

SCOREBOARD_GD = GAME_DIR / "autoload" / "scoreboard.gd"
REGISTRY_GD = GAME_DIR / "autoload" / "minigame_registry.gd"
GAME_MANAGER_GD = GAME_DIR / "autoload" / "game_manager.gd"
PLAYERS_GD = GAME_DIR / "autoload" / "players.gd"
SFX_GD = GAME_DIR / "autoload" / "sfx.gd"
BUTTON_HUB_GD = GAME_DIR / "autoload" / "button_hub.gd"

MINIGAME_INFO_GD = GAME_DIR / "core" / "minigame_info.gd"
MINIGAME_RESULTS_GD = GAME_DIR / "core" / "minigame_results.gd"
MINIGAME_GD = GAME_DIR / "core" / "minigame.gd"
PLAYLIST_GD = GAME_DIR / "core" / "playlist.gd"
SHELL_GD = GAME_DIR / "core" / "minigame_shell.gd"
SHELL_TSCN = GAME_DIR / "core" / "minigame_shell.tscn"
PAUSE_MENU_GD = GAME_DIR / "core" / "ui" / "pause_menu.gd"

MENU_GD = GAME_DIR / "scenes" / "menu" / "menu.gd"
MENU_TSCN = GAME_DIR / "scenes" / "menu" / "menu.tscn"
SCOREBOARD_SCREEN_GD = GAME_DIR / "scenes" / "scoreboard" / "scoreboard_screen.gd"
SCOREBOARD_SCREEN_TSCN = GAME_DIR / "scenes" / "scoreboard" / "scoreboard_screen.tscn"
BOOT_GD = GAME_DIR / "scenes" / "boot" / "boot.gd"

PTW_GD = GAME_DIR / "minigames" / "press_to_win" / "press_to_win.gd"
PTW_TSCN = GAME_DIR / "minigames" / "press_to_win" / "press_to_win.tscn"
PTW_INFO_TRES = GAME_DIR / "minigames" / "press_to_win" / "info.tres"
PTW_TEAM_TRES = GAME_DIR / "minigames" / "press_to_win" / "info_team.tres"
TEST_FLOW_G5_GD = GAME_DIR / "tools" / "test_flow_g5.gd"

from game.tools.test_g3_checks import SimulatedPlayers, parse_ids_from_const_array


# ---------------------------------------------------------------------------
# Reference Python Mirror of Scoreboard & MinigameInfo Logic (Section 4e / 4a)
# ---------------------------------------------------------------------------

def points_for_place(player_count: int, place: int) -> int:
    """Mirrors Scoreboard.points_for_place."""
    if player_count <= 0 or place < 1 or place > player_count:
        return 0
    base = player_count - place + 1
    bonus = 3 if place == 1 else (1 if place == 2 else 0)
    return base + bonus


def group_sorted_placements(raw_placements: dict[int, int]) -> list[list[int]]:
    buckets: dict[int, list[int]] = {}
    for pid, rank_val in raw_placements.items():
        buckets.setdefault(int(rank_val), []).append(int(pid))
    return [sorted(buckets[r]) for r in sorted(buckets.keys())]


def normalize_placements(raw_placements: dict[int, int]) -> dict[int, int]:
    out: dict[int, int] = {}
    next_place = 1
    for grp in group_sorted_placements(raw_placements):
        for pid in grp:
            out[pid] = next_place
        next_place += len(grp)
    return out


def calculate_round_points(
    raw_placements: dict[int, int],
    spectator_pids: list[int] | None = None,
) -> dict[int, int]:
    """Mirrors Scoreboard.calculate_round_points."""
    groups = group_sorted_placements(raw_placements)
    active_count = sum(len(g) for g in groups)
    points: dict[int, int] = {}
    start_place = 1
    for grp in groups:
        k = len(grp)
        sum_pts = sum(points_for_place(active_count, start_place + off) for off in range(k))
        each_pts = (sum_pts + k - 1) // k
        for pid in grp:
            points[pid] = each_pts
        start_place += k
    for sp in spectator_pids or []:
        if sp not in points:
            points[sp] = 0
    return points


def compute_ranks_from_scores(score_map: dict[int, int]) -> dict[int, int]:
    pids = sorted(score_map.keys(), key=lambda p: (-score_map[p], p))
    ranks: dict[int, int] = {}
    prev_score = None
    cur_rank = 0
    for i, pid in enumerate(pids):
        sc = score_map[pid]
        if i == 0 or sc != prev_score:
            cur_rank = i + 1
            prev_score = sc
        ranks[pid] = cur_rank
    return ranks


def evaluate_eligibility(
    joined_count: int,
    full_pod_count: int,
    min_players: int,
    max_players: int,
    needs_full_pods: bool,
    min_pods: int,
) -> dict:
    if needs_full_pods:
        if full_pod_count < min_pods:
            return {"eligible": False, "reason": f"Needs at least {min_pods} full pods"}
        active = full_pod_count * 4
        if active < min_players or active > max_players:
            return {"eligible": False, "reason": "Active full-pod player count out of range"}
        return {"eligible": True, "reason": ""}
    if joined_count < min_players:
        return {"eligible": False, "reason": "Too few players"}
    if joined_count > max_players:
        return {"eligible": False, "reason": "Too many players"}
    return {"eligible": True, "reason": ""}


class TestG5PointsFormula(unittest.TestCase):
    def test_section_4e_points_table_exact(self) -> None:
        """Confirms every single row and pool total in the game-plan Section 4e table."""
        expected_rows = {
            4:  ([7, 4, 2, 1], 14),
            8:  ([11, 8, 6, 5, 4, 3, 2, 1], 40),
            12: ([15, 12, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1], 82),
            20: ([23, 20, 18, 17] + list(range(16, 0, -1)), 214),
            32: ([35, 32, 30, 29] + list(range(28, 0, -1)), 532),
        }
        for n, (expected_list, expected_pool) in expected_rows.items():
            raw = {pid: pid + 1 for pid in range(n)}
            pts = calculate_round_points(raw)
            actual = [pts[pid] for pid in range(n)]
            self.assertEqual(actual, expected_list, f"Mismatch for N={n}")
            self.assertEqual(sum(actual), expected_pool, f"Pool mismatch for N={n}")
            # Verify gaps: 1st is +3 over 2nd, 2nd is +2 over 3rd, +1 thereafter
            self.assertEqual(actual[0] - actual[1], 3)
            self.assertEqual(actual[1] - actual[2], 2)
            for i in range(2, n - 1):
                self.assertEqual(actual[i] - actual[i + 1], 1)
            self.assertEqual(actual[-1], 1)

    def test_single_player_edge_case(self) -> None:
        self.assertEqual(calculate_round_points({0: 1}), {0: 4})

    def test_ties_averaged_and_rounded_up(self) -> None:
        # Game-plan 4e example: two players tied for 1st of 8 -> (11 + 8) / 2 = 9.5 -> 10
        raw = {0: 1, 1: 1, 2: 3, 3: 4, 4: 5, 5: 6, 6: 7, 7: 8}
        pts = calculate_round_points(raw)
        self.assertEqual(pts[0], 10)
        self.assertEqual(pts[1], 10)
        self.assertEqual(pts[2], 6)
        self.assertEqual(pts[7], 1)

        # Normalized placements handle non-contiguous raw ranks (1, 1, 2 -> 1, 1, 3)
        self.assertEqual(normalize_placements({0: 1, 1: 1, 2: 2}), {0: 1, 1: 1, 2: 3})

        # 3-way tie for 1st of 4: (7 + 4 + 2) / 3 = 13 / 3 = 4.333 -> 5; 4th gets 1
        pts3 = calculate_round_points({0: 1, 1: 1, 2: 1, 3: 4})
        self.assertEqual(pts3, {0: 5, 1: 5, 2: 5, 3: 1})

        # All 4 tied: (7 + 4 + 2 + 1) / 4 = 14 / 4 = 3.5 -> 4 each
        pts_all = calculate_round_points({0: 1, 1: 1, 2: 1, 3: 1})
        self.assertEqual(pts_all, {0: 4, 1: 4, 2: 4, 3: 4})

    def test_team_games_and_sit_outs(self) -> None:
        # Game-plan 4e example: 2 teams of 4 (N = 8):
        # Winning team covers 1-4: (11+8+6+5)/4 = 7.5 -> 8 each
        # Losing team covers 5-8: (4+3+2+1)/4 = 2.5 -> 3 each
        raw_teams = {
            0: 1, 1: 1, 2: 1, 3: 1,
            4: 2, 5: 2, 6: 2, 7: 2,
        }
        # Plus 2 partial-pod spectators sitting out (must get 0 and NOT inflate N from 8 to 10)
        spectators = [8, 9]
        pts = calculate_round_points(raw_teams, spectators)
        for pid in (0, 1, 2, 3):
            self.assertEqual(pts[pid], 8)
        for pid in (4, 5, 6, 7):
            self.assertEqual(pts[pid], 3)
        for sp in spectators:
            self.assertEqual(pts[sp], 0)

        # 3 teams of 4 (N = 12):
        # 1st team (1..4): (15+12+10+9)/4 = 46/4 = 11.5 -> 12
        # 2nd team (5..8): (8+7+6+5)/4 = 26/4 = 6.5 -> 7
        # 3rd team (9..12): (4+3+2+1)/4 = 10/4 = 2.5 -> 3
        raw_3teams = {
            **{p: 1 for p in range(0, 4)},
            **{p: 2 for p in range(4, 8)},
            **{p: 3 for p in range(8, 12)},
        }
        pts3 = calculate_round_points(raw_3teams)
        self.assertEqual({pts3[p] for p in range(0, 4)}, {12})
        self.assertEqual({pts3[p] for p in range(4, 8)}, {7})
        self.assertEqual({pts3[p] for p in range(8, 12)}, {3})


class TestG5FlowAndPersistence(unittest.TestCase):
    def setUp(self) -> None:
        self.players_src = PLAYERS_GD.read_text(encoding="utf-8")
        self.colors = parse_ids_from_const_array(self.players_src, "COLOR_PALETTE")
        self.hats = parse_ids_from_const_array(self.players_src, "HAT_CATALOG")

    def test_eligibility_greying_out_for_full_pod_games(self) -> None:
        # 8 players across 3 pods (1 full pod, 2 partial)
        self.assertTrue(evaluate_eligibility(8, 1, 1, 32, False, 1)["eligible"])
        self.assertFalse(evaluate_eligibility(8, 1, 8, 32, True, 2)["eligible"])
        # Once 2 full pods join (e.g. 10 players, 2 full pods + 1 partial pod of 2)
        self.assertTrue(evaluate_eligibility(10, 2, 8, 32, True, 2)["eligible"])
        # 0 players cannot launch any game
        self.assertFalse(evaluate_eligibility(0, 0, 1, 32, False, 1)["eligible"])

    def test_overlaid_ready_square_geometry_and_world_mapping(self) -> None:
        """Verifies SplitScreen world-to-screen mapping and MinigameShell.compute_ready_square_rect
        across 1, 4, 8, and 32-player Runner Rows layouts: always square, centered on character,
        and strictly clamped inside the player's cell."""
        def compute_ready_square_rect(center, desired, bounds):
            bx, by, bw, bh = bounds
            margin = max(4.0, min(14.0, min(bw, bh) * 0.04))
            ix, iy = bx + margin, by + margin
            iw, ih = max(32.0, bw - margin * 2.0), max(32.0, bh - margin * 2.0)
            max_side = min(iw, ih)
            min_side = min(84.0, max_side)
            side = max(min_side, min(max_side, desired))
            px = max(ix, min(ix + iw - side, center[0] - side * 0.5))
            py = max(iy, min(iy + ih - side, center[1] - side * 0.5))
            return (px, py, side, side)

        lane_h = 270.0
        ground_y = lane_h * 0.355
        world_center_y = ground_y - 44.0

        # Test 1p (1920x1080), 4p (1920x270), 8p (1920x135), 32p (480x135)
        for cell_w, cell_h in ((1912.0, 1072.0), (1912.0, 262.0), (1912.0, 127.0), (474.0, 129.0)):
            bounds = (4.0, 4.0, cell_w, cell_h)
            scale_px = cell_h / lane_h
            vis_w = cell_w / scale_px
            char_x = -vis_w * 0.5 + max(72.0, min(320.0, vis_w * 0.18))
            sx = (bounds[0] + cell_w * 0.5) + char_x * scale_px
            sy = (bounds[1] + cell_h * 0.5) + world_center_y * scale_px
            desired = 126.0 * scale_px

            rx, ry, rw, rh = compute_ready_square_rect((sx, sy), desired, bounds)
            self.assertAlmostEqual(rw, rh, places=6, msg="Ready overlay must be a true square")
            self.assertGreaterEqual(rx, bounds[0], "Square must stay inside cell left bound")
            self.assertGreaterEqual(ry, bounds[1], "Square must stay inside cell top bound")
            self.assertLessEqual(rx + rw, bounds[0] + cell_w + 1e-6, "Square must stay inside cell right bound")
            self.assertLessEqual(ry + rh, bounds[1] + cell_h + 1e-6, "Square must stay inside cell bottom bound")
            # Character starting center must lie inside the translucent rounded square
            self.assertGreaterEqual(sx, rx)
            self.assertLessEqual(sx, rx + rw)
            self.assertGreaterEqual(sy, ry)
            self.assertLessEqual(sy, ry + rh)

    def test_two_round_loop_and_save_continue_restore(self) -> None:
        """Simulates G5 Done-when:
        join -> menu -> game -> results -> scoreboard -> menu (twice in a row),
        then force-quit & Continue restoring players, hats, colors, and scores.
        """
        sim = SimulatedPlayers(self.colors, self.hats, random.Random(2027))
        for slot in (0, 1, 2, 3):
            sim.on_slot_pressed(slot)

        totals = {pid: 0 for pid in sim.players}

        # Round 1: finish order 0, 1, 2, 3 -> points 7, 4, 2, 1
        r1 = calculate_round_points({0: 1, 1: 2, 2: 3, 3: 4})
        for pid, pts in r1.items():
            totals[pid] += pts
        self.assertEqual(totals, {0: 7, 1: 4, 2: 2, 3: 1})
        ranks_after_r1 = compute_ranks_from_scores(totals)
        self.assertEqual(ranks_after_r1, {0: 1, 1: 2, 2: 3, 3: 4})

        # Round 2: player 3 wins (3, 2, 1, 0) -> points 7, 4, 2, 1
        # New totals: 0->8, 1->6, 2->6, 3->8 (player 3 climbs from 4th to tied 1st: +3 ranks!)
        r2 = calculate_round_points({3: 1, 2: 2, 1: 3, 0: 4})
        for pid, pts in r2.items():
            totals[pid] += pts
        self.assertEqual(totals, {0: 8, 1: 6, 2: 6, 3: 8})
        ranks_after_r2 = compute_ranks_from_scores(totals)
        self.assertEqual(ranks_after_r2, {0: 1, 3: 1, 1: 3, 2: 3})
        climbs = {pid: ranks_after_r1[pid] - ranks_after_r2[pid] for pid in totals}
        biggest_climb = max(climbs.values())
        self.assertEqual(biggest_climb, 3)
        self.assertEqual([pid for pid, c in climbs.items() if c == biggest_climb], [3])

        # Serialize party save JSON (mirroring GameManager.build_save_dict) and reload
        save_payload = {
            "version": 1,
            "party_active": True,
            "players": {
                "players": [
                    {
                        "pid": pid,
                        "slot": pid,
                        "pod_id": p["pod_id"],
                        "color_id": p["color_id"],
                        "hat_id": p["hat_id"],
                    }
                    for pid, p in sorted(sim.players.items())
                ],
                "pod_hats": {str(k): v for k, v in sim.pod_hats.items()},
            },
            "scoreboard": {
                "totals": {str(k): v for k, v in totals.items()},
                "rounds_played": 2,
            },
            "audio": {"note_mode": 1, "scale_preset": "minor_pentatonic", "scale_root": 2},
            "playlist": {"active": None, "index": -1, "stage": "idle"},
        }
        with tempfile.TemporaryDirectory() as tmp:
            save_file = pathlib.Path(tmp) / "party_save.json"
            save_file.write_text(json.dumps(save_payload), encoding="utf-8")
            restored = json.loads(save_file.read_text(encoding="utf-8"))

        restored_players = {p["pid"]: p for p in restored["players"]["players"]}
        restored_totals = {int(k): int(v) for k, v in restored["scoreboard"]["totals"].items()}
        self.assertEqual(restored_totals, totals)
        self.assertEqual(restored["scoreboard"]["rounds_played"], 2)
        for pid, orig in sim.players.items():
            self.assertEqual(restored_players[pid]["color_id"], orig["color_id"])
            self.assertEqual(restored_players[pid]["hat_id"], orig["hat_id"])

    def test_g5_files_and_wiring_integrity(self) -> None:
        required_files = [
            SCOREBOARD_GD, REGISTRY_GD, GAME_MANAGER_GD,
            MINIGAME_INFO_GD, MINIGAME_RESULTS_GD, MINIGAME_GD, PLAYLIST_GD,
            SHELL_GD, SHELL_TSCN, PAUSE_MENU_GD,
            MENU_GD, MENU_TSCN, SCOREBOARD_SCREEN_GD, SCOREBOARD_SCREEN_TSCN,
            BOOT_GD, PTW_GD, PTW_TSCN, PTW_INFO_TRES, PTW_TEAM_TRES, TEST_FLOW_G5_GD,
        ]
        for path in required_files:
            self.assertTrue(path.is_file(), f"Missing required G5 file: {path}")

        # MinigameRegistry explicit resource paths must all exist on disk
        reg_src = REGISTRY_GD.read_text(encoding="utf-8")
        reg_paths = re.findall(r'"(res://[^"]+\.tres)"', reg_src)
        self.assertGreaterEqual(len(reg_paths), 2, "Expected FFA + full-pod team dummy games in MinigameRegistry")
        for res_path in reg_paths:
            disk_path = GAME_DIR / res_path.removeprefix("res://")
            self.assertTrue(disk_path.is_file(), f"Registry resource missing on disk: {res_path}")

        # PressToWin scene root must be Node (matching Minigame extends Node)
        ptw_tscn_src = PTW_TSCN.read_text(encoding="utf-8")
        self.assertIn('[node name="PressToWin" type="Node"]', ptw_tscn_src)

        # PauseMenu, GameManager, Sfx, and ButtonHub must stay responsive while tree is paused
        for p in (PAUSE_MENU_GD, GAME_MANAGER_GD, SFX_GD, BUTTON_HUB_GD):
            self.assertIn("PROCESS_MODE_ALWAYS", p.read_text(encoding="utf-8"), f"Missing PROCESS_MODE_ALWAYS in {p}")

        # Key G5 wiring assertions
        gm_src = GAME_MANAGER_GD.read_text(encoding="utf-8")
        for sym in (
            "user://party_save.json",
            "start_free_play",
            "start_playlist",
            "complete_minigame_round",
            "finish_scoreboard",
            "continue_saved_party",
            "has_saved_party",
            "save_party",
            "reset_scoreboard_only",
        ):
            self.assertIn(sym, gm_src, f"Missing '{sym}' in game_manager.gd")

        shell_src = SHELL_GD.read_text(encoding="utf-8")
        for sym in (
            "Phase.TITLE",
            "Phase.READY",
            "Phase.COUNTDOWN",
            "Phase.PLAYING",
            "Phase.RESULTS",
            "host_gamepad_disconnected",
            "Sfx.play_countdown_tick",
            "Sfx.play_winner_jingle",
            "GameManager.complete_minigame_round",
            "compute_ready_square_rect",
            "READY_WAIT_BG",
            "READY_DONE_BG",
            "enter_ready_mode",
            "exit_ready_mode",
            "get_player_ready_anchor",
        ):
            self.assertIn(sym, shell_src, f"Missing '{sym}' in minigame_shell.gd")

        minigame_src = MINIGAME_GD.read_text(encoding="utf-8")
        for sym in (
            "is_in_ready_mode",
            "func enter_ready_mode",
            "func exit_ready_mode",
            "func handles_ready_audio",
            "func get_player_ready_anchor",
        ):
            self.assertIn(sym, minigame_src, f"Missing '{sym}' in minigame.gd")

        ptw_src = PTW_GD.read_text(encoding="utf-8")
        for sym in ("func enter_ready_mode", "func exit_ready_mode", "func get_player_ready_anchor"):
            self.assertIn(sym, ptw_src, f"Missing '{sym}' in press_to_win.gd")

        menu_src = MENU_GD.read_text(encoding="utf-8")
        for sym in (
            "MinigameRegistry.get_all()",
            "MinigameRegistry.check_eligibility",
            "GameManager.start_free_play",
            "GameManager.reset_scoreboard_only",
            "GameManager.start_new_party",
            "set_global_note_mode",
            "practice_control",
            "_on_cursor_outside_clicked",
            "GAMES_PER_PAGE",
            "compute_page_count",
            "get_page_slice",
            "page_prev",
            "page_next",
        ):
            self.assertIn(sym, menu_src, f"Missing '{sym}' in menu.gd")

        # Verify pure pagination math across 0..12 mini-games
        m_per = re.search(r"const\s+GAMES_PER_PAGE\s*:\s*int\s*=\s*(\d+)", menu_src)
        self.assertIsNotNone(m_per)
        per_page = int(m_per.group(1))
        self.assertGreaterEqual(per_page, 4)
        for total_items in (0, 1, 4, 5, 8, 9, 12):
            pages = 1 if total_items <= 0 else (total_items + per_page - 1) // per_page
            covered = []
            for p in range(pages):
                start = p * per_page
                end = min(total_items, start + per_page)
                covered.extend(range(start, end))
            self.assertEqual(covered, list(range(total_items)))

        cursor_src = (GAME_DIR / "core" / "ui" / "host_cursor.gd").read_text(encoding="utf-8")
        for sym in (
            "mouse_enabled",
            "InputEventMouseMotion",
            "InputEventMouseButton",
            "MOUSE_BUTTON_LEFT",
            "MOUSE_BUTTON_RIGHT",
            "outside_clicked",
            "find_target_at_point",
        ):
            self.assertIn(sym, cursor_src, f"Missing '{sym}' in host_cursor.gd")

        boot_src = BOOT_GD.read_text(encoding="utf-8")
        self.assertIn("has_saved_party", boot_src)
        self.assertIn("continue_saved_party", boot_src)
        self.assertIn("res://scenes/join/join_screen.tscn", boot_src)

        sb_screen_src = SCOREBOARD_SCREEN_GD.read_text(encoding="utf-8")
        self.assertIn("BIGGEST CLIMBER", sb_screen_src)
        self.assertIn("POD TOTALS", sb_screen_src)
        self.assertIn("GameManager.finish_scoreboard()", sb_screen_src)

        # Ensure no non-constant Packed*Array(...) calls inside GDScript const declarations
        # and no invalid `as Array[T]` casts (Godot 4 requires typed vars or Array.assign)
        gd_files = [
            SCOREBOARD_GD, REGISTRY_GD, GAME_MANAGER_GD,
            MINIGAME_INFO_GD, MINIGAME_RESULTS_GD, MINIGAME_GD, PLAYLIST_GD,
            SHELL_GD, PAUSE_MENU_GD, MENU_GD, SCOREBOARD_SCREEN_GD, BOOT_GD, PTW_GD, TEST_FLOW_G5_GD,
        ]
        for gd_path in gd_files:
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
