#!/usr/bin/env python3
"""Generate unmistakable placeholder art PNGs under game/art/ for Blocking Arrows (G9).

Run from repo root:
    python3 game/tools/generate_reaction_placeholders.py

By default existing files are preserved so your hand-drawn Affinity art is
never overwritten. Pass --force to regenerate placeholders.
"""

from __future__ import annotations

import argparse
import pathlib
import sys

TOOLS_DIR = pathlib.Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from generate_templates import Canvas, RGBA
from generate_runner_placeholders import draw_placeholder_box


INK: RGBA = (30, 32, 40, 255)
WHITE: RGBA = (255, 255, 255, 255)


def draw_thick_line(
    c: Canvas,
    x0: int,
    y0: int,
    x1: int,
    y1: int,
    color: RGBA,
    thickness: int = 8,
) -> None:
    steps = max(abs(x1 - x0), abs(y1 - y0), 1)
    r = max(1, thickness // 2)
    for i in range(steps + 1):
        t = i / steps
        x = int(round(x0 + (x1 - x0) * t))
        y = int(round(y0 + (y1 - y0) * t))
        c.fill_rect(x - r, y - r, x + r + 1, y + r + 1, color)


def make_bg(path: pathlib.Path) -> None:
    """1280x720 archery training lane placeholder background."""
    c = Canvas(1280, 720, (242, 237, 226, 255))
    c.draw_grid(64, (228, 222, 210, 255))
    # Subtle dojo floor band along bottom
    c.fill_rect(0, 560, 1280, 720, (214, 198, 174, 255))
    c.hline(0, 1280, 560, INK, thickness=8)
    draw_placeholder_box(
        c,
        18,
        18,
        1262,
        544,
        fill=(242, 237, 226, 0),
        border=(150, 144, 134, 255),
        accent=(188, 182, 170, 255),
        lines=[
            ("PLACEHOLDER", 5),
            ("BLOCKING ARROWS LANE BG", 4),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def make_wall(path: pathlib.Path) -> None:
    """256x384 wooden target wall behind the player (embedded arrows stick here)."""
    c = Canvas(256, 384, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        18,
        12,
        238,
        372,
        fill=(186, 142, 96, 255),
        border=INK,
        accent=(126, 88, 52, 255),
        lines=[
            ("PLACEHOLDER", 2),
            ("WALL", 4),
            ("MISSES", 2),
        ],
        border_thickness=10,
    )
    # Horizontal plank seams
    for y in (96, 188, 280):
        c.hline(28, 228, y, (118, 82, 48, 255), thickness=4)
    c.save_png(path)


def make_instructor_idle(path: pathlib.Path) -> None:
    """256x384 archery instructor standing idle on the right side of the lane."""
    c = Canvas(256, 384, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        16,
        16,
        240,
        368,
        fill=(148, 176, 206, 255),
        border=INK,
        accent=(76, 106, 140, 255),
        lines=[
            ("PLACEHOLDER", 2),
            ("ARCHER", 3),
            ("IDLE", 4),
        ],
        border_thickness=10,
    )
    c.save_png(path)


def make_instructor_draw(path: pathlib.Path) -> None:
    """256x384 archery instructor drawing bow back (tense aim state)."""
    c = Canvas(256, 384, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        16,
        16,
        240,
        368,
        fill=(242, 194, 96, 255),
        border=(186, 86, 24, 255),
        accent=INK,
        lines=[
            ("PLACEHOLDER", 2),
            ("ARCHER", 3),
            ("DRAW", 4),
            ("READY...", 2),
        ],
        border_thickness=10,
    )
    # Bold bow & pulled arrow glyph on the left edge facing the player
    draw_thick_line(c, 24, 112, 62, 192, INK, thickness=10)
    draw_thick_line(c, 62, 192, 24, 272, INK, thickness=10)
    draw_thick_line(c, 16, 192, 118, 192, (196, 52, 40, 255), thickness=8)
    c.save_png(path)


def make_instructor_fire(path: pathlib.Path) -> None:
    """256x384 archery instructor follow-through pose right after firing."""
    c = Canvas(256, 384, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        16,
        16,
        240,
        368,
        fill=(232, 118, 94, 255),
        border=INK,
        accent=(156, 46, 34, 255),
        lines=[
            ("PLACEHOLDER", 2),
            ("ARCHER", 3),
            ("FIRE!", 4),
        ],
        border_thickness=10,
    )
    c.save_png(path)


def make_arrow(path: pathlib.Path) -> None:
    """256x96 intact arrow pointing left (embedded in the wall behind the player)."""
    c = Canvas(256, 96, (0, 0, 0, 0))
    # Shaft
    c.fill_rect(54, 38, 224, 58, (186, 134, 78, 255))
    c.stroke_rect(54, 38, 224, 58, INK, thickness=5)
    # Arrowhead on the left
    draw_thick_line(c, 14, 48, 66, 22, INK, thickness=12)
    draw_thick_line(c, 14, 48, 66, 74, INK, thickness=12)
    draw_thick_line(c, 26, 48, 62, 30, (210, 218, 226, 255), thickness=8)
    draw_thick_line(c, 26, 48, 62, 66, (210, 218, 226, 255), thickness=8)
    # Red fletching feathers on the right
    draw_thick_line(c, 200, 40, 242, 16, (218, 64, 52, 255), thickness=12)
    draw_thick_line(c, 200, 56, 242, 80, (218, 64, 52, 255), thickness=12)
    draw_thick_line(c, 198, 40, 242, 16, INK, thickness=4)
    draw_thick_line(c, 198, 56, 242, 80, INK, thickness=4)
    c.save_png(path)


def make_arrow_half_front(path: pathlib.Path) -> None:
    """160x96 front (arrowhead) half of a sliced arrow."""
    c = Canvas(160, 96, (0, 0, 0, 0))
    c.fill_rect(54, 36, 144, 60, (186, 134, 78, 255))
    c.stroke_rect(54, 36, 144, 60, INK, thickness=5)
    # Diagonal clean cut edge on right
    draw_thick_line(c, 138, 32, 150, 64, WHITE, thickness=6)
    draw_thick_line(c, 14, 48, 66, 20, INK, thickness=12)
    draw_thick_line(c, 14, 48, 66, 76, INK, thickness=12)
    draw_thick_line(c, 26, 48, 62, 28, (214, 222, 232, 255), thickness=8)
    draw_thick_line(c, 26, 48, 62, 68, (214, 222, 232, 255), thickness=8)
    c.save_png(path)


def make_arrow_half_back(path: pathlib.Path) -> None:
    """160x96 back (fletching) half of a sliced arrow."""
    c = Canvas(160, 96, (0, 0, 0, 0))
    c.fill_rect(18, 36, 118, 60, (186, 134, 78, 255))
    c.stroke_rect(18, 36, 118, 60, INK, thickness=5)
    # Diagonal clean cut edge on left
    draw_thick_line(c, 12, 32, 24, 64, WHITE, thickness=6)
    # Fletching on right
    draw_thick_line(c, 102, 38, 146, 14, (218, 64, 52, 255), thickness=12)
    draw_thick_line(c, 102, 58, 146, 82, (218, 64, 52, 255), thickness=12)
    draw_thick_line(c, 100, 38, 146, 14, INK, thickness=4)
    draw_thick_line(c, 100, 58, 146, 82, INK, thickness=4)
    c.save_png(path)


def make_slash(path: pathlib.Path) -> None:
    """256x256 bright sword slash arc placeholder (tintable)."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    draw_thick_line(c, 42, 214, 214, 42, INK, thickness=34)
    draw_thick_line(c, 46, 210, 210, 46, WHITE, thickness=22)
    draw_thick_line(c, 74, 224, 224, 74, (220, 238, 252, 225), thickness=10)
    c.save_png(path)


def make_title_card(path: pathlib.Path) -> None:
    """800x600 placeholder title card for Blocking Arrows."""
    c = Canvas(800, 600, (244, 240, 232, 255))
    draw_placeholder_box(
        c,
        20,
        20,
        780,
        580,
        fill=(242, 222, 198, 255),
        border=INK,
        accent=(198, 72, 54, 255),
        lines=[
            ("PLACEHOLDER", 5),
            ("BLOCKING ARROWS", 5),
            ("TITLE CARD (800X600)", 3),
        ],
        border_thickness=10,
    )
    c.save_png(path)


def make_menu_icon(path: pathlib.Path) -> None:
    """400x300 placeholder menu icon for Blocking Arrows."""
    c = Canvas(400, 300, (244, 240, 232, 255))
    draw_placeholder_box(
        c,
        12,
        12,
        388,
        288,
        fill=(244, 220, 194, 255),
        border=INK,
        accent=(198, 72, 54, 255),
        lines=[
            ("PLACEHOLDER", 3),
            ("BLOCKING ARROWS", 3),
            ("MENU ICON", 3),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def generate_all(art_dir: pathlib.Path, force: bool = False) -> list[pathlib.Path]:
    targets = [
        (art_dir / "background" / "blocking_arrows_bg.png", make_bg),
        (art_dir / "objects" / "blocking_arrows_wall.png", make_wall),
        (art_dir / "objects" / "blocking_arrows_instructor_idle.png", make_instructor_idle),
        (art_dir / "objects" / "blocking_arrows_instructor_draw.png", make_instructor_draw),
        (art_dir / "objects" / "blocking_arrows_instructor_fire.png", make_instructor_fire),
        (art_dir / "objects" / "blocking_arrows_arrow.png", make_arrow),
        (art_dir / "objects" / "blocking_arrows_arrow_half_front.png", make_arrow_half_front),
        (art_dir / "objects" / "blocking_arrows_arrow_half_back.png", make_arrow_half_back),
        (art_dir / "objects" / "blocking_arrows_slash.png", make_slash),
        (art_dir / "ui" / "blocking_arrows_title_card.png", make_title_card),
        (art_dir / "ui" / "blocking_arrows_icon.png", make_menu_icon),
    ]
    written: list[pathlib.Path] = []
    for path, fn in targets:
        if force or not path.exists():
            fn(path)
            written.append(path)
    return written


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate Blocking Arrows placeholder PNGs under game/art/.")
    parser.add_argument("--force", action="store_true", help="Overwrite existing art PNGs.")
    args = parser.parse_args()

    art_dir = TOOLS_DIR.parent / "art"
    written = generate_all(art_dir, force=args.force)
    for p in written:
        print(f"Wrote {p.relative_to(TOOLS_DIR.parent.parent)}")
    if not written:
        print("All Blocking Arrows placeholder PNGs already exist (use --force to overwrite).")


if __name__ == "__main__":
    main()
