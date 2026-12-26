#!/usr/bin/env python3
"""Generate unmistakable placeholder art PNGs under game/art/ for Flappy Sword Flying (G10).

Run from repo root:
    python3 game/tools/generate_flappy_sword_placeholders.py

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
PURPLE_DARK: RGBA = (78, 30, 118, 255)
PURPLE_MID: RGBA = (146, 66, 206, 255)
PURPLE_GLOW: RGBA = (212, 146, 255, 255)
GOLD: RGBA = (232, 184, 52, 255)
RED_LION: RGBA = (206, 58, 44, 255)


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


def make_sky_bg(path: pathlib.Path) -> None:
    """1920x1080 wuxia flying-sword sky backdrop placeholder."""
    c = Canvas(1920, 1080, (224, 238, 248, 255))
    c.draw_grid(96, (206, 224, 238, 255))
    # Soft horizon clouds band
    c.fill_rect(0, 760, 1920, 1080, (238, 244, 248, 255))
    c.hline(0, 1920, 760, (176, 198, 218, 255), thickness=6)
    draw_placeholder_box(
        c,
        36,
        36,
        1884,
        1044,
        fill=(224, 238, 248, 0),
        border=(126, 154, 184, 255),
        accent=(166, 190, 214, 255),
        lines=[
            ("PLACEHOLDER", 7),
            ("FLAPPY SWORD SKY BG", 6),
        ],
        border_thickness=10,
    )
    c.save_png(path)


def make_top_scenery(path: pathlib.Path) -> None:
    """1920x320 top mountain/cloud scenery strip where the giant monster peeks & looms."""
    c = Canvas(1920, 320, (198, 218, 236, 255))
    c.draw_grid(64, (182, 204, 224, 255))
    # Stylized distant mountain ridge blocks along bottom edge
    ridge = (128, 152, 178, 255)
    for mx in (120, 480, 960, 1440, 1760):
        draw_thick_line(c, mx - 180, 316, mx, 140, ridge, thickness=24)
        draw_thick_line(c, mx, 140, mx + 180, 316, ridge, thickness=24)
    c.fill_rect(0, 260, 1920, 320, (112, 136, 162, 255))
    c.hline(0, 1920, 312, INK, thickness=8)
    draw_placeholder_box(
        c,
        18,
        14,
        1902,
        294,
        fill=(198, 218, 236, 0),
        border=(86, 108, 134, 255),
        accent=(138, 160, 184, 255),
        lines=[
            ("PLACEHOLDER - TOP SCENERY STRIP", 4),
            ("MOUNTAIN RIDGE & MONSTER STAGE", 3),
        ],
        border_thickness=6,
    )
    c.save_png(path)


def make_flying_sword(path: pathlib.Path) -> None:
    """256x96 horizontal wuxia flying sword pointing right (rides beneath character feet)."""
    c = Canvas(256, 96, (0, 0, 0, 0))
    # Pommel & grip (left)
    c.fill_rect(14, 38, 56, 58, (156, 96, 52, 255))
    c.stroke_rect(14, 38, 56, 58, INK, thickness=5)
    # Crossguard
    c.fill_rect(54, 20, 74, 76, GOLD)
    c.stroke_rect(54, 20, 74, 76, INK, thickness=5)
    # White/silver blade (tint-friendly highlight)
    c.fill_rect(74, 34, 210, 62, (238, 244, 252, 255))
    c.stroke_rect(74, 34, 210, 62, INK, thickness=5)
    c.hline(78, 206, 48, (176, 194, 214, 255), thickness=4)
    # Pointed tip (right)
    draw_thick_line(c, 206, 36, 244, 48, INK, thickness=10)
    draw_thick_line(c, 206, 60, 244, 48, INK, thickness=10)
    draw_thick_line(c, 204, 42, 236, 48, WHITE, thickness=6)
    draw_thick_line(c, 204, 54, 236, 48, WHITE, thickness=6)
    c.save_png(path)


def make_wall_normal(path: pathlib.Path) -> None:
    """256x640 Act 1 normal stone/wood/grass vertical obstacle wall."""
    c = Canvas(256, 640, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        12,
        10,
        244,
        630,
        fill=(146, 174, 126, 255),
        border=INK,
        accent=(86, 118, 72, 255),
        lines=[
            ("PLACEHOLDER", 2),
            ("NORMAL", 4),
            ("WALL", 4),
            ("ACT 1", 3),
        ],
        border_thickness=10,
    )
    # Stone/brick seams
    for y in (110, 210, 430, 530):
        c.hline(22, 234, y, (88, 114, 74, 255), thickness=5)
    c.save_png(path)


def make_wall_qi(path: pathlib.Path) -> None:
    """256x640 Act 2 corrupted purple-Qi obstacle wall."""
    c = Canvas(256, 640, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        12,
        10,
        244,
        630,
        fill=(128, 60, 182, 255),
        border=INK,
        accent=PURPLE_GLOW,
        lines=[
            ("PLACEHOLDER", 2),
            ("PURPLE QI", 3),
            ("WALL", 4),
            ("ACT 2", 3),
        ],
        border_thickness=10,
    )
    # Swirling energy crack bands
    for y in (96, 196, 444, 544):
        draw_thick_line(c, 28, y, 228, y + 26, PURPLE_GLOW, thickness=8)
    c.save_png(path)


def make_qi_stream(path: pathlib.Path) -> None:
    """256x256 swirling purple Qi energy stream orb/ribbon."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    # Layered glowing purple core + swirl arcs
    c.fill_rect(48, 48, 208, 208, (148, 62, 216, 170))
    c.stroke_rect(48, 48, 208, 208, PURPLE_DARK, thickness=8)
    draw_thick_line(c, 28, 128, 128, 28, PURPLE_GLOW, thickness=14)
    draw_thick_line(c, 128, 28, 228, 128, PURPLE_GLOW, thickness=14)
    draw_thick_line(c, 228, 128, 128, 228, PURPLE_MID, thickness=14)
    draw_thick_line(c, 128, 228, 28, 128, PURPLE_MID, thickness=14)
    c.fill_rect(96, 96, 160, 160, (238, 206, 255, 225))
    c.save_png(path)


def make_monster_peek(path: pathlib.Path) -> None:
    """512x320 giant monster peeking ominously over the top scenery ridge."""
    c = Canvas(512, 320, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        24,
        54,
        488,
        308,
        fill=(96, 48, 128, 255),
        border=INK,
        accent=PURPLE_GLOW,
        lines=[
            ("PLACEHOLDER", 3),
            ("GIANT MONSTER", 4),
            ("PEEKING...", 4),
        ],
        border_thickness=10,
    )
    # Glowing eyes peeking near top
    c.fill_rect(144, 82, 214, 118, GOLD)
    c.stroke_rect(144, 82, 214, 118, INK, thickness=6)
    c.fill_rect(298, 82, 368, 118, GOLD)
    c.stroke_rect(298, 82, 368, 118, INK, thickness=6)
    c.save_png(path)


def make_monster_idle(path: pathlib.Path) -> None:
    """512x320 giant monster looming onscreen during Act 2 chase."""
    c = Canvas(512, 320, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        16,
        16,
        496,
        304,
        fill=(112, 46, 152, 255),
        border=INK,
        accent=PURPLE_GLOW,
        lines=[
            ("PLACEHOLDER", 3),
            ("GIANT MONSTER", 4),
            ("CHASE / QI", 4),
        ],
        border_thickness=10,
    )
    # Horns & glowing eyes
    draw_thick_line(c, 58, 72, 24, 14, PURPLE_GLOW, thickness=14)
    draw_thick_line(c, 454, 72, 488, 14, PURPLE_GLOW, thickness=14)
    c.fill_rect(148, 56, 218, 92, GOLD)
    c.stroke_rect(148, 56, 218, 92, INK, thickness=6)
    c.fill_rect(294, 56, 364, 92, GOLD)
    c.stroke_rect(294, 56, 364, 92, INK, thickness=6)
    c.save_png(path)


def make_monster_roar(path: pathlib.Path) -> None:
    """512x320 giant monster roaring wide to trigger Act 2."""
    c = Canvas(512, 320, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        14,
        14,
        498,
        306,
        fill=(172, 46, 138, 255),
        border=GOLD,
        accent=INK,
        lines=[
            ("PLACEHOLDER", 3),
            ("GIANT MONSTER", 4),
            ("ROAR!!", 6),
        ],
        border_thickness=12,
    )
    # Roar shockwave rays
    draw_thick_line(c, 20, 44, 86, 86, GOLD, thickness=10)
    draw_thick_line(c, 492, 44, 426, 86, GOLD, thickness=10)
    draw_thick_line(c, 20, 276, 86, 234, PURPLE_GLOW, thickness=10)
    draw_thick_line(c, 492, 276, 426, 234, PURPLE_GLOW, thickness=10)
    c.save_png(path)


def make_lion_cache(path: pathlib.Path) -> None:
    """512x320 slightly transparent Chinese lion dance vehicle cache placeholder."""
    c = Canvas(512, 320, (0, 0, 0, 0))
    # Slightly translucent (~72% alpha) crimson & gold lion dance silhouette
    # so characters beneath/inside remain clearly readable (also previews G11-G13).
    draw_placeholder_box(
        c,
        24,
        24,
        488,
        296,
        fill=(206, 62, 46, 178),
        border=(236, 188, 56, 230),
        accent=(255, 238, 176, 210),
        lines=[
            ("PLACEHOLDER (TRANSLUCENT)", 2),
            ("LION DANCE", 5),
            ("VEHICLE CACHE", 4),
        ],
        border_thickness=12,
    )
    # Stylized lion eyes & mane tufts along top
    c.fill_rect(354, 62, 408, 102, (255, 250, 220, 220))
    c.stroke_rect(354, 62, 408, 102, INK, thickness=6)
    c.fill_rect(376, 74, 396, 94, INK)
    for tx in (64, 134, 204, 274):
        c.fill_rect(tx, 14, tx + 42, 40, (246, 204, 72, 220))
        c.stroke_rect(tx, 14, tx + 42, 40, INK, thickness=4)
    c.save_png(path)


def make_title_card(path: pathlib.Path) -> None:
    """800x600 placeholder title card for Flappy Sword Flying."""
    c = Canvas(800, 600, (232, 240, 248, 255))
    draw_placeholder_box(
        c,
        20,
        20,
        780,
        580,
        fill=(216, 204, 242, 255),
        border=INK,
        accent=PURPLE_MID,
        lines=[
            ("PLACEHOLDER", 5),
            ("FLAPPY SWORD", 5),
            ("TITLE CARD (800X600)", 3),
        ],
        border_thickness=10,
    )
    c.save_png(path)


def make_menu_icon(path: pathlib.Path) -> None:
    """400x300 placeholder menu icon for Flappy Sword Flying."""
    c = Canvas(400, 300, (232, 240, 248, 255))
    draw_placeholder_box(
        c,
        12,
        12,
        388,
        288,
        fill=(216, 204, 242, 255),
        border=INK,
        accent=PURPLE_MID,
        lines=[
            ("PLACEHOLDER", 3),
            ("FLAPPY SWORD", 3),
            ("MENU ICON", 3),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def generate_all(art_dir: pathlib.Path, force: bool = False) -> list[pathlib.Path]:
    targets = [
        (art_dir / "background" / "flappy_sword_sky_bg.png", make_sky_bg),
        (art_dir / "background" / "flappy_sword_top_scenery.png", make_top_scenery),
        (art_dir / "objects" / "flappy_sword_sword.png", make_flying_sword),
        (art_dir / "objects" / "flappy_sword_wall_normal.png", make_wall_normal),
        (art_dir / "objects" / "flappy_sword_wall_qi.png", make_wall_qi),
        (art_dir / "objects" / "flappy_sword_qi_stream.png", make_qi_stream),
        (art_dir / "objects" / "flappy_sword_monster_peek.png", make_monster_peek),
        (art_dir / "objects" / "flappy_sword_monster_idle.png", make_monster_idle),
        (art_dir / "objects" / "flappy_sword_monster_roar.png", make_monster_roar),
        (art_dir / "objects" / "flappy_sword_lion_cache.png", make_lion_cache),
        (art_dir / "ui" / "flappy_sword_title_card.png", make_title_card),
        (art_dir / "ui" / "flappy_sword_icon.png", make_menu_icon),
    ]
    written: list[pathlib.Path] = []
    for path, fn in targets:
        if force or not path.exists():
            fn(path)
            written.append(path)
    return written


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate Flappy Sword Flying placeholder PNGs under game/art/.")
    parser.add_argument("--force", action="store_true", help="Overwrite existing art PNGs.")
    args = parser.parse_args()

    art_dir = TOOLS_DIR.parent / "art"
    written = generate_all(art_dir, force=args.force)
    for p in written:
        print(f"Wrote {p.relative_to(TOOLS_DIR.parent.parent)}")
    if not written:
        print("All Flappy Sword Flying placeholder PNGs already exist (pass --force to overwrite).")


if __name__ == "__main__":
    main()
