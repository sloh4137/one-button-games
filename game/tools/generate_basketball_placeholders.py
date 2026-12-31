#!/usr/bin/env python3
"""Generate unmistakable placeholder art PNGs under game/art/ for Stage 9 Basketball (G13).

Run from repo root:
    python3 game/tools/generate_basketball_placeholders.py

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


INK: RGBA = (30, 32, 40, 255)
WHITE: RGBA = (255, 255, 255, 255)
CREAM: RGBA = (248, 240, 224, 255)
ORANGE: RGBA = (232, 114, 38, 255)
ORANGE_DARK: RGBA = (176, 74, 20, 255)
CRIMSON: RGBA = (202, 60, 37, 255)
COBALT: RGBA = (62, 112, 168, 255)
GOLD: RGBA = (234, 186, 48, 255)
WOOD_LIGHT: RGBA = (230, 194, 140, 255)
WOOD_MID: RGBA = (214, 174, 118, 255)
WOOD_LINE: RGBA = (182, 138, 84, 255)
SKY_TOP: RGBA = (236, 228, 210, 255)
BANNER_RED: RGBA = (188, 52, 42, 255)
SWIPE_CYAN: RGBA = (104, 224, 244, 235)


def make_court_bg(path: pathlib.Path) -> None:
    """1920x1080 celebratory wuxia courtyard basketball court backdrop placeholder."""
    c = Canvas(1920, 1080, SKY_TOP)
    c.draw_grid(96, (224, 214, 196, 255))

    # Festive pavilion upper banner & crowd silhouettes
    c.fill_rect(0, 0, 1920, 118, (46, 52, 68, 255))
    c.hline(0, 1920, 118, GOLD, thickness=6)

    # Festive red lanterns hanging near top
    for lx in (240, 520, 800, 1120, 1400, 1680):
        draw_thick_line(c, lx, 118, lx, 168, GOLD, thickness=4)
        draw_circle_filled(c, lx, 192, 26, BANNER_RED)
        draw_ring(c, lx, 192, 26, 4, GOLD)

    # Background arena grandstand wall
    c.fill_rect(0, 740, 1920, 980, (218, 206, 184, 255))
    c.hline(0, 1920, 740, (162, 148, 126, 255), thickness=6)

    # Hardwood court floor strip (y = 980..1080)
    c.fill_rect(0, 980, 1920, 1080, WOOD_LIGHT)
    for x in range(0, 1920, 160):
        c.fill_rect(x, 1004, x + 80, 1028, WOOD_MID)
        c.fill_rect(x + 80, 1036, x + 160, 1060, WOOD_MID)
    c.hline(0, 1920, 980, INK, thickness=8)

    # Center court divider line & painted court markings
    draw_thick_line(c, 960, 740, 960, 980, (186, 172, 152, 255), thickness=6)
    draw_ring(c, 960, 860, 84, 6, (186, 172, 152, 255))
    c.vline(960, 980, 1080, WHITE, thickness=8)

    draw_placeholder_box(
        c,
        420,
        245,
        1500,
        430,
        fill=(248, 240, 224, 170),
        border=(148, 134, 112, 255),
        accent=GOLD,
        lines=[
            ("PLACEHOLDER", 5),
            ("BASKETBALL COURT BG", 4),
        ],
        border_thickness=6,
    )
    c.save_png(path)


def make_basketball(path: pathlib.Path) -> None:
    """128x128 unmistakable basketball sprite with bold seam lines."""
    c = Canvas(128, 128, (0, 0, 0, 0))
    cx, cy, r = 64, 64, 54
    draw_circle_filled(c, cx, cy, r + 4, INK)
    draw_circle_filled(c, cx, cy, r - 2, ORANGE)
    # Subtle lower shadow crescent
    draw_circle_filled(c, cx + 6, cy + 8, r - 12, ORANGE_DARK)
    draw_circle_filled(c, cx - 2, cy - 2, r - 12, ORANGE)
    # Gloss highlight
    draw_circle_filled(c, cx - 18, cy - 18, 12, (255, 186, 116, 220))
    # Classic basketball black seams
    c.hline(cx - r + 4, cx + r - 4, cy, INK, thickness=6)
    c.vline(cx, cy - r + 4, cy + r - 4, INK, thickness=6)
    draw_ring(c, cx - 42, cy, 34, 5, INK)
    draw_ring(c, cx + 42, cy, 34, 5, INK)
    # Clean outer silhouette ring
    draw_ring(c, cx, cy, r, 6, INK)
    c.save_png(path)


def make_hoop(path: pathlib.Path, facing_right: bool) -> None:
    """256x384 hoop stanchion, backboard, orange rim, and crisp white net.

    Left hoop (facing_right=True) has backboard on the left and rim extending right.
    Right hoop (facing_right=False) is mirrored horizontally.
    """
    c = Canvas(256, 384, (0, 0, 0, 0))

    def mx(x: int) -> int:
        return x if facing_right else (255 - x)

    def fill_m(x0: int, y0: int, x1: int, y1: int, col: RGBA) -> None:
        a, b = mx(x0), mx(x1)
        c.fill_rect(min(a, b), y0, max(a, b), y1, col)

    def stroke_m(x0: int, y0: int, x1: int, y1: int, col: RGBA, t: int = 4) -> None:
        a, b = mx(x0), mx(x1)
        c.stroke_rect(min(a, b), y0, max(a, b), y1, col, thickness=t)

    # Support pole & horizontal arm
    fill_m(12, 130, 34, 380, (86, 92, 108, 255))
    stroke_m(12, 130, 34, 380, INK, 4)
    fill_m(26, 138, 66, 162, (86, 92, 108, 255))
    stroke_m(26, 138, 66, 162, INK, 4)

    # Backboard
    fill_m(54, 24, 82, 238, CREAM)
    stroke_m(54, 24, 82, 238, INK, 5)
    fill_m(62, 118, 76, 178, CRIMSON if facing_right else COBALT)

    # Rim bracket & orange rim bar
    fill_m(82, 168, 212, 186, ORANGE)
    stroke_m(82, 168, 212, 186, INK, 5)

    # Crisp woven white net hanging from rim (x = 92..204, y = 186..288)
    top_xs = [96, 116, 136, 156, 176, 198]
    bot_xs = [110, 126, 142, 158, 174, 188]
    for i in range(len(top_xs)):
        draw_thick_line(c, mx(top_xs[i]), 186, mx(bot_xs[i]), 282, WHITE, thickness=5)
        if i + 1 < len(top_xs):
            draw_thick_line(c, mx(top_xs[i]), 186, mx(bot_xs[i + 1]), 282, (230, 236, 244, 220), thickness=4)
            draw_thick_line(c, mx(top_xs[i + 1]), 186, mx(bot_xs[i]), 282, (230, 236, 244, 220), thickness=4)
    draw_thick_line(c, mx(106), 282, mx(192), 282, WHITE, thickness=5)

    c.save_png(path)


def make_swipe_fx(path: pathlib.Path) -> None:
    """192x192 energetic steal/swat arc flash facing right."""
    c = Canvas(192, 192, (0, 0, 0, 0))
    for r, col in ((74, (255, 224, 96, 190)), (56, SWIPE_CYAN), (38, WHITE)):
        for deg in range(-65, 66, 4):
            rad = math.radians(deg)
            x = int(52 + math.cos(rad) * r)
            y = int(96 + math.sin(rad) * r)
            draw_circle_filled(c, x, y, 7, col)
    draw_thick_line(c, 58, 62, 156, 78, WHITE, thickness=6)
    draw_thick_line(c, 58, 96, 170, 96, GOLD, thickness=8)
    draw_thick_line(c, 58, 130, 156, 114, WHITE, thickness=6)
    c.save_png(path)


def make_ui_card(path: pathlib.Path, width: int, height: int, mode_label: str, accent: RGBA) -> None:
    """Title card (800x600) or menu icon (400x300) for 1v1 or 2v2 Basketball."""
    c = Canvas(width, height, CREAM)
    c.draw_grid(max(24, width // 16), (236, 226, 206, 255))

    scale = 4 if width >= 700 else 2
    draw_placeholder_box(
        c,
        16,
        16,
        width - 16,
        height - 16,
        fill=(248, 240, 224, 240),
        border=INK,
        accent=accent,
        lines=[
            ("PLACEHOLDER", scale),
            ("BASKETBALL", scale),
            (mode_label, scale),
        ],
        border_thickness=8 if width >= 700 else 5,
    )

    # Decorative basketball & parabolic arc at bottom
    bx = width // 4
    by = int(height * 0.78)
    r = 38 if width >= 700 else 20
    draw_circle_filled(c, bx, by, r + 3, INK)
    draw_circle_filled(c, bx, by, r - 1, ORANGE)
    c.hline(bx - r + 2, bx + r - 2, by, INK, thickness=3)
    c.vline(bx, by - r + 2, by + r - 2, INK, thickness=3)

    hx = int(width * 0.78)
    hy = int(height * 0.64)
    for step in range(1, 9):
        u = step / 9.0
        px = int(bx + (hx - bx) * u)
        py = int(by + (hy - by) * u - math.sin(u * math.pi) * (height * 0.22))
        draw_circle_filled(c, px, py, 7 if width >= 700 else 4, GOLD)
    c.fill_rect(hx - 24, hy, hx + 24, hy + 10, ORANGE)
    c.stroke_rect(hx - 24, hy, hx + 24, hy + 10, INK, thickness=3)

    c.save_png(path)


def generate_all(force: bool = False) -> list[pathlib.Path]:
    game_dir = TOOLS_DIR.parent
    art_dir = game_dir / "art"
    specs: list[tuple[pathlib.Path, callable]] = [
        (art_dir / "background" / "bball_court_bg.png", make_court_bg),
        (art_dir / "objects" / "bball_ball.png", make_basketball),
        (art_dir / "objects" / "bball_hoop_left.png", lambda p: make_hoop(p, True)),
        (art_dir / "objects" / "bball_hoop_right.png", lambda p: make_hoop(p, False)),
        (art_dir / "objects" / "bball_swipe_fx.png", make_swipe_fx),
        (art_dir / "ui" / "pod_basketball_1v1_title_card.png", lambda p: make_ui_card(p, 800, 600, "1V1 TOURNAMENT", CRIMSON)),
        (art_dir / "ui" / "pod_basketball_1v1_icon.png", lambda p: make_ui_card(p, 400, 300, "1V1", CRIMSON)),
        (art_dir / "ui" / "pod_basketball_2v2_title_card.png", lambda p: make_ui_card(p, 800, 600, "2V2 TOURNAMENT", COBALT)),
        (art_dir / "ui" / "pod_basketball_2v2_icon.png", lambda p: make_ui_card(p, 400, 300, "2V2", COBALT)),
    ]

    written: list[pathlib.Path] = []
    for path, builder in specs:
        if force or not path.exists():
            builder(path)
            written.append(path)
    return written


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate Stage 9 Basketball placeholder PNGs.")
    parser.add_argument("--force", action="store_true", help="Overwrite existing placeholder PNGs.")
    args = parser.parse_args()
    written = generate_all(force=args.force)
    print(f"Generated {len(written)} Stage 9 Basketball placeholder PNG(s).")


if __name__ == "__main__":
    main()
