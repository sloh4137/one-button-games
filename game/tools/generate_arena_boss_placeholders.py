#!/usr/bin/env python3
"""Generate unmistakable placeholder art PNGs under game/art/ for Stage 8 Arena Boss Fight (G12b).

Run from repo root:
    python3 game/tools/generate_arena_boss_placeholders.py

By default existing files are preserved so your hand-drawn Affinity art is
never overwritten. Pass --force to regenerate placeholders.
"""

from __future__ import annotations

import argparse
import math
import pathlib
import sys

TOOLS_DIR = pathlib.Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from generate_templates import Canvas, RGBA
from generate_runner_placeholders import draw_placeholder_box
from generate_pod_platformer_placeholders import draw_circle_filled, draw_ring, draw_thick_line


INK: RGBA = (28, 28, 38, 255)
WHITE: RGBA = (255, 255, 255, 255)
GOLD: RGBA = (242, 201, 76, 255)
GOLD_BRIGHT: RGBA = (255, 244, 168, 255)
JADE: RGBA = (79, 209, 165, 255)
JADE_DARK: RGBA = (36, 118, 92, 255)
PURPLE_DEEP: RGBA = (48, 20, 76, 255)
PURPLE_DARK: RGBA = (82, 32, 128, 255)
PURPLE_MID: RGBA = (158, 68, 224, 255)
PURPLE_GLOW: RGBA = (220, 158, 255, 255)
CRIMSON: RGBA = (218, 64, 62, 255)
CYAN: RGBA = (108, 224, 242, 255)
STONE_DARK: RGBA = (68, 60, 82, 255)
STONE_LIGHT: RGBA = (106, 94, 124, 255)


def make_boss_bg(path: pathlib.Path) -> None:
    """1920x1080 corrupted temple boss chamber backdrop framing the central 3x3 grid."""
    c = Canvas(1920, 1080, (36, 28, 52, 255))
    # Subtle gradient bands from dark violet sky to misty temple floor
    for band in range(9):
        y0 = band * 120
        y1 = min(1080, y0 + 120)
        r = 34 + band * 4
        g = 26 + band * 3
        b = 50 + band * 4
        c.fill_rect(0, y0, 1920, y1, (r, g, b, 255))

    # Faint 3x3 stone chamber guide grid inside full-screen playable bounds [64..1856] x [436..1016]
    c.fill_rect(64, 436, 1856, 1016, (48, 38, 68, 255))
    for cx in (64, 661, 1259, 1856):
        c.vline(cx, 436, 1016, (88, 70, 118, 255), thickness=4)
    for ry in (436, 668, 848, 1016):
        c.hline(64, 1856, ry, (88, 70, 118, 255), thickness=4)

    # Slim ornate left & right dragon pillars framing the wide 3x3 combat arena
    for px0, px1 in ((0, 64), (1856, 1920)):
        c.fill_rect(px0, 74, px1, 1016, STONE_DARK)
        c.stroke_rect(px0 + 4, 80, px1 - 4, 1010, INK, thickness=4)
        c.fill_rect(px0 + 12, 108, px1 - 12, 984, (56, 48, 72, 255))
        c.stroke_rect(px0 + 12, 108, px1 - 12, 984, STONE_LIGHT, thickness=3)
        # Row Qi emitter runes aligned to the 3 rows (centers 552, 758, 932)
        inner_x = px1 - 24 if px0 == 0 else px0 + 24
        for row_cy in (552, 758, 932):
            draw_circle_filled(c, inner_x, row_cy, 16, PURPLE_DEEP)
            draw_ring(c, inner_x, row_cy, 16, 4, PURPLE_GLOW)
            draw_circle_filled(c, inner_x, row_cy, 6, CRIMSON)

    # Upper boss sanctum arch
    c.hline(64, 1856, 436, GOLD, thickness=5)
    for col_cx in (363, 960, 1557):
        draw_circle_filled(c, col_cx, 428, 14, PURPLE_DEEP)
        draw_ring(c, col_cx, 428, 14, 4, PURPLE_GLOW)

    draw_placeholder_box(
        c,
        240,
        104,
        1680,
        408,
        fill=(48, 34, 70, 0),
        border=(124, 96, 164, 255),
        accent=(160, 120, 210, 255),
        lines=[
            ("PLACEHOLDER", 5),
            ("BOSS CHAMBER BG 3X3", 4),
        ],
        border_thickness=6,
    )
    c.save_png(path)


def _draw_boss_base(c: Canvas, body_col: RGBA, eye_col: RGBA, mouth_open: bool, title: str) -> None:
    # Dark Qi aura behind giant monster
    draw_circle_filled(c, 320, 218, 178, (110, 38, 168, 92))
    draw_ring(c, 320, 218, 182, 8, PURPLE_GLOW)

    # Horns
    draw_thick_line(c, 195, 130, 118, 42, GOLD, thickness=22)
    draw_thick_line(c, 195, 130, 118, 42, INK, thickness=6)
    draw_thick_line(c, 445, 130, 522, 42, GOLD, thickness=22)
    draw_thick_line(c, 445, 130, 522, 42, INK, thickness=6)

    # Giant rounded silhouette
    draw_circle_filled(c, 320, 224, 154, INK)
    draw_circle_filled(c, 320, 224, 144, body_col)
    draw_ring(c, 320, 224, 126, 6, PURPLE_GLOW)

    # Claws on left & right
    for cx in (110, 530):
        draw_circle_filled(c, cx, 290, 54, INK)
        draw_circle_filled(c, cx, 290, 46, body_col)
        draw_ring(c, cx, 290, 34, 5, CRIMSON)

    # Fierce eyes
    for ex in (254, 386):
        draw_circle_filled(c, ex, 182, 26, INK)
        draw_circle_filled(c, ex, 182, 18, eye_col)
        draw_circle_filled(c, ex, 182, 7, INK)

    # Mouth
    if mouth_open:
        draw_circle_filled(c, 320, 274, 62, INK)
        draw_circle_filled(c, 320, 274, 50, (148, 28, 52, 255))
        # Fangs
        for fx in (282, 306, 334, 358):
            c.fill_rect(fx - 6, 226, fx + 6, 248, WHITE)
            c.stroke_rect(fx - 6, 226, fx + 6, 248, INK, thickness=3)
    else:
        c.fill_rect(256, 262, 384, 284, INK)
        for fx in (276, 364):
            c.fill_rect(fx - 7, 254, fx + 7, 274, WHITE)

    # Unmistakable placeholder banner
    c.fill_rect(176, 342, 464, 392, (255, 255, 255, 232))
    c.stroke_rect(176, 342, 464, 392, INK, thickness=4)
    c.draw_text(192, 354, "PLACEHOLDER " + title, INK, 2)


def make_boss_idle(path: pathlib.Path) -> None:
    c = Canvas(640, 420, (0, 0, 0, 0))
    _draw_boss_base(c, PURPLE_DARK, GOLD_BRIGHT, False, "BOSS IDLE")
    c.save_png(path)


def make_boss_attack(path: pathlib.Path) -> None:
    c = Canvas(640, 420, (0, 0, 0, 0))
    _draw_boss_base(c, (108, 36, 152, 255), CRIMSON, False, "BOSS ATK")
    # Glowing Qi orbs in both claws
    for cx in (110, 530):
        draw_circle_filled(c, cx, 290, 32, PURPLE_GLOW)
        draw_ring(c, cx, 290, 44, 6, CRIMSON)
    c.save_png(path)


def make_boss_roar(path: pathlib.Path) -> None:
    c = Canvas(640, 420, (0, 0, 0, 0))
    _draw_boss_base(c, (124, 32, 134, 255), CRIMSON, True, "BOSS ROAR")
    # Shockwave arcs radiating outward
    draw_ring(c, 320, 224, 198, 6, CRIMSON)
    c.save_png(path)


def make_boss_stunned(path: pathlib.Path) -> None:
    c = Canvas(640, 420, (0, 0, 0, 0))
    _draw_boss_base(c, (88, 62, 124, 255), GOLD, True, "FEED PILL")
    # Dizzy golden spiral stars above head
    for sx in (224, 320, 416):
        draw_circle_filled(c, sx, 68, 16, GOLD_BRIGHT)
        draw_ring(c, sx, 68, 16, 4, INK)
    c.save_png(path)


def make_boss_peaceful(path: pathlib.Path) -> None:
    """512x512 giant peaceful purified player character blob."""
    c = Canvas(512, 512, (0, 0, 0, 0))
    # Radiant golden halo
    draw_circle_filled(c, 256, 266, 212, (255, 244, 168, 110))
    draw_ring(c, 256, 266, 216, 8, GOLD)

    # Big cute blob body (jade-gold friendly spirit color)
    draw_circle_filled(c, 256, 286, 158, INK)
    draw_circle_filled(c, 256, 286, 146, JADE)
    # Rosy cheeks
    draw_circle_filled(c, 168, 296, 24, (255, 168, 178, 220))
    draw_circle_filled(c, 344, 296, 24, (255, 168, 178, 220))
    # Happy smiling eyes & grin
    for ex in (202, 310):
        draw_circle_filled(c, ex, 248, 18, INK)
        draw_circle_filled(c, ex - 5, 242, 6, WHITE)
    draw_thick_line(c, 222, 304, 256, 324, INK, thickness=10)
    draw_thick_line(c, 256, 324, 290, 304, INK, thickness=10)

    # Cute golden lotus crown on top
    for ox, oy in ((-44, -18), (0, -34), (44, -18)):
        draw_circle_filled(c, 256 + ox, 134 + oy, 30, GOLD)
        draw_ring(c, 256 + ox, 134 + oy, 30, 5, INK)

    c.fill_rect(96, 424, 416, 476, (255, 255, 255, 232))
    c.stroke_rect(96, 424, 416, 476, INK, thickness=4)
    c.draw_text(112, 438, "PLACEHOLDER PEACEFUL", INK, 2)
    c.save_png(path)


def make_qi_node(path: pathlib.Path, variant: str) -> None:
    """192x192 moving Qi Node (normal, armored, cracked, or break)."""
    c = Canvas(192, 192, (0, 0, 0, 0))
    cx, cy = 96, 96
    if variant == "normal":
        draw_circle_filled(c, cx, cy, 74, (214, 150, 255, 96))
        draw_circle_filled(c, cx, cy, 56, INK)
        draw_circle_filled(c, cx, cy, 48, PURPLE_MID)
        draw_circle_filled(c, cx, cy, 26, GOLD_BRIGHT)
        draw_ring(c, cx, cy, 64, 5, CYAN)
        label = "QI NODE"
    elif variant == "armored":
        draw_circle_filled(c, cx, cy, 78, (108, 224, 242, 92))
        # Octagonal/boxy armor shell
        c.fill_rect(26, 26, 166, 166, INK)
        c.fill_rect(34, 34, 158, 158, (76, 114, 152, 255))
        c.stroke_rect(34, 34, 158, 158, CYAN, thickness=7)
        draw_circle_filled(c, cx, cy, 44, PURPLE_MID)
        draw_circle_filled(c, cx, cy, 20, GOLD_BRIGHT)
        label = "ARMOR 2"
    elif variant == "cracked":
        draw_circle_filled(c, cx, cy, 76, (242, 201, 76, 108))
        c.fill_rect(30, 30, 162, 162, INK)
        c.fill_rect(38, 38, 154, 154, (112, 78, 128, 255))
        draw_circle_filled(c, cx, cy, 46, CRIMSON)
        draw_circle_filled(c, cx, cy, 22, GOLD_BRIGHT)
        # Jagged crack lines
        draw_thick_line(c, 36, 46, 96, 96, GOLD_BRIGHT, thickness=7)
        draw_thick_line(c, 96, 96, 154, 62, GOLD_BRIGHT, thickness=7)
        draw_thick_line(c, 96, 96, 122, 156, GOLD_BRIGHT, thickness=7)
        label = "CRACK 1"
    else:  # break
        for ang_deg in range(0, 360, 45):
            rad = math.radians(ang_deg)
            x1 = int(cx + math.cos(rad) * 24)
            y1 = int(cy + math.sin(rad) * 24)
            x2 = int(cx + math.cos(rad) * 84)
            y2 = int(cy + math.sin(rad) * 84)
            draw_thick_line(c, x1, y1, x2, y2, GOLD_BRIGHT, thickness=12)
            draw_thick_line(c, x1, y1, x2, y2, PURPLE_GLOW, thickness=5)
        draw_circle_filled(c, cx, cy, 34, WHITE)
        label = "BREAK"

    c.fill_rect(34, 144, 158, 174, (255, 255, 255, 224))
    c.stroke_rect(34, 144, 158, 174, INK, thickness=3)
    c.draw_text(44, 152, label, INK, 2)
    c.save_png(path)


def make_qi_wave_h(path: pathlib.Path) -> None:
    """512x170 horizontal purple Qi wave for Row Attacks."""
    c = Canvas(512, 170, (0, 0, 0, 0))
    c.fill_rect(0, 12, 512, 158, (142, 46, 212, 192))
    c.fill_rect(0, 34, 512, 136, (194, 96, 252, 228))
    c.fill_rect(0, 66, 512, 104, (255, 232, 255, 240))
    c.hline(0, 512, 16, PURPLE_GLOW, thickness=6)
    c.hline(0, 512, 154, PURPLE_GLOW, thickness=6)
    for x in range(32, 512, 96):
        draw_thick_line(c, x, 38, x + 44, 85, WHITE, thickness=7)
        draw_thick_line(c, x + 44, 85, x, 132, WHITE, thickness=7)
    c.save_png(path)


def make_qi_wave_v(path: pathlib.Path) -> None:
    """240x512 vertical purple Qi wave for Column Attacks."""
    c = Canvas(240, 512, (0, 0, 0, 0))
    c.fill_rect(18, 0, 222, 512, (142, 46, 212, 192))
    c.fill_rect(48, 0, 192, 512, (194, 96, 252, 228))
    c.fill_rect(90, 0, 150, 512, (255, 232, 255, 240))
    c.vline(22, 0, 512, PURPLE_GLOW, thickness=6)
    c.vline(218, 0, 512, PURPLE_GLOW, thickness=6)
    for y in range(32, 512, 96):
        draw_thick_line(c, 58, y, 120, y + 44, WHITE, thickness=7)
        draw_thick_line(c, 182, y, 120, y + 44, WHITE, thickness=7)
    c.save_png(path)


def make_minion(path: pathlib.Path, frame: int) -> None:
    """192x192 homing boss minion wisp/imp."""
    c = Canvas(192, 192, (0, 0, 0, 0))
    bob = -8 if frame == 1 else 8
    cy = 96 + bob
    draw_circle_filled(c, 96, cy, 66, (180, 62, 218, 92))
    draw_circle_filled(c, 96, cy, 50, INK)
    draw_circle_filled(c, 96, cy, 42, CRIMSON)
    draw_ring(c, 96, cy, 42, 5, PURPLE_GLOW)
    # Little horns & glowing eyes
    draw_thick_line(c, 68, cy - 34, 52, cy - 58, GOLD, thickness=10)
    draw_thick_line(c, 124, cy - 34, 140, cy - 58, GOLD, thickness=10)
    draw_circle_filled(c, 78, cy - 4, 10, GOLD_BRIGHT)
    draw_circle_filled(c, 114, cy - 4, 10, GOLD_BRIGHT)
    c.fill_rect(42, 148, 150, 176, (255, 255, 255, 224))
    c.stroke_rect(42, 148, 150, 176, INK, thickness=3)
    c.draw_text(52, 156, "MINION %d" % frame, INK, 2)
    c.save_png(path)


def make_golden_lotus(path: pathlib.Path) -> None:
    """192x192 rare shimmering Golden Revival Lotus (revives 1 ghost pod)."""
    c = Canvas(192, 192, (0, 0, 0, 0))
    cx, cy = 96, 102
    draw_circle_filled(c, cx, cy, 80, (255, 240, 152, 110))
    draw_ring(c, cx, cy, 82, 5, GOLD_BRIGHT)
    # Petals
    for dx, dy, r in ((-48, 10, 32), (48, 10, 32), (-26, -18, 34), (26, -18, 34), (0, -34, 34)):
        draw_circle_filled(c, cx + dx, cy + dy, r, INK)
        draw_circle_filled(c, cx + dx, cy + dy, r - 6, GOLD)
    draw_circle_filled(c, cx, cy + 4, 24, GOLD_BRIGHT)
    draw_circle_filled(c, cx, cy + 4, 12, JADE)
    c.fill_rect(36, 146, 156, 176, (255, 255, 255, 232))
    c.stroke_rect(36, 146, 156, 176, INK, thickness=3)
    c.draw_text(48, 154, "REVIVE", INK, 2)
    c.save_png(path)


def make_purifying_pill(path: pathlib.Path) -> None:
    """256x256 radiant golden Purifying Cultivation Pill."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    cx, cy = 128, 128
    draw_circle_filled(c, cx, cy, 112, (255, 244, 168, 110))
    draw_ring(c, cx, cy, 108, 7, GOLD_BRIGHT)
    draw_circle_filled(c, cx, cy, 78, INK)
    draw_circle_filled(c, cx, cy, 70, GOLD)
    draw_ring(c, cx, cy, 52, 6, WHITE)
    draw_circle_filled(c, cx - 20, cy - 22, 16, WHITE)
    c.fill_rect(54, 188, 202, 224, (255, 255, 255, 236))
    c.stroke_rect(54, 188, 202, 224, INK, thickness=4)
    c.draw_text(68, 198, "PURE PILL", INK, 2)
    c.save_png(path)


def make_title_card(path: pathlib.Path) -> None:
    c = Canvas(800, 600, (38, 28, 56, 255))
    draw_placeholder_box(
        c,
        24,
        24,
        776,
        576,
        fill=(48, 34, 72, 255),
        border=GOLD,
        accent=PURPLE_GLOW,
        lines=[
            ("PLACEHOLDER", 4),
            ("STAGE 8 BOSS FIGHT", 4),
            ("PURIFY THE GIANT MONSTER", 3),
        ],
        border_thickness=10,
    )
    c.save_png(path)


def make_menu_icon(path: pathlib.Path) -> None:
    c = Canvas(400, 300, (44, 30, 66, 255))
    draw_placeholder_box(
        c,
        14,
        14,
        386,
        286,
        fill=(56, 36, 84, 255),
        border=GOLD,
        accent=CRIMSON,
        lines=[
            ("PLACEHOLDER", 3),
            ("BOSS FIGHT", 3),
            ("3X3 ARENA", 2),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--force", action="store_true", help="Overwrite existing files")
    args = parser.parse_args()

    art_dir = TOOLS_DIR.parent / "art"
    jobs = [
        (art_dir / "background" / "boss_arena_bg.png", make_boss_bg),
        (art_dir / "objects" / "boss_monster_idle.png", make_boss_idle),
        (art_dir / "objects" / "boss_monster_attack.png", make_boss_attack),
        (art_dir / "objects" / "boss_monster_roar.png", make_boss_roar),
        (art_dir / "objects" / "boss_monster_stunned.png", make_boss_stunned),
        (art_dir / "objects" / "boss_monster_peaceful.png", make_boss_peaceful),
        (art_dir / "objects" / "boss_qi_node.png", lambda p: make_qi_node(p, "normal")),
        (art_dir / "objects" / "boss_qi_node_armored.png", lambda p: make_qi_node(p, "armored")),
        (art_dir / "objects" / "boss_qi_node_cracked.png", lambda p: make_qi_node(p, "cracked")),
        (art_dir / "objects" / "boss_qi_node_break.png", lambda p: make_qi_node(p, "break")),
        (art_dir / "objects" / "boss_qi_wave_h.png", make_qi_wave_h),
        (art_dir / "objects" / "boss_qi_wave_v.png", make_qi_wave_v),
        (art_dir / "objects" / "boss_minion_01.png", lambda p: make_minion(p, 1)),
        (art_dir / "objects" / "boss_minion_02.png", lambda p: make_minion(p, 2)),
        (art_dir / "objects" / "boss_golden_lotus.png", make_golden_lotus),
        (art_dir / "objects" / "boss_purifying_pill.png", make_purifying_pill),
        (art_dir / "ui" / "pod_arena_boss_title_card.png", make_title_card),
        (art_dir / "ui" / "pod_arena_boss_icon.png", make_menu_icon),
    ]

    created = 0
    skipped = 0
    for out_path, fn in jobs:
        out_path.parent.mkdir(parents=True, exist_ok=True)
        if out_path.exists() and not args.force:
            skipped += 1
            continue
        fn(out_path)
        created += 1

    print(f"Stage 8 Boss placeholders: {created} created, {skipped} preserved ({len(jobs)} total).")


if __name__ == "__main__":
    main()
