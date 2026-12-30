#!/usr/bin/env python3
"""Generate unmistakable placeholder art PNGs under game/art/ for Stage 7 Arena Waves (Pill Refining).

Run from repo root:
    python3 game/tools/generate_arena_waves_placeholders.py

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
GOLD: RGBA = (236, 188, 54, 255)
GOLD_BRIGHT: RGBA = (255, 240, 152, 255)
JADE: RGBA = (78, 184, 136, 255)
JADE_DARK: RGBA = (40, 118, 86, 255)
PURPLE_DARK: RGBA = (72, 26, 112, 255)
PURPLE_MID: RGBA = (146, 62, 208, 255)
PURPLE_GLOW: RGBA = (214, 150, 255, 255)
CRIMSON: RGBA = (204, 62, 54, 255)
BRONZE: RGBA = (146, 102, 56, 255)
BRONZE_DARK: RGBA = (92, 60, 30, 255)


def make_waves_bg(path: pathlib.Path) -> None:
    """1920x1080 alchemy pavilion courtyard backdrop placeholder."""
    c = Canvas(1920, 1080, (226, 234, 232, 255))
    c.draw_grid(96, (210, 220, 218, 255))
    # Subtle misty mountain silhouette & alchemy sanctuary pillars
    c.fill_rect(0, 760, 1920, 1080, (208, 218, 214, 255))
    c.hline(0, 1920, 760, (148, 168, 162, 255), thickness=6)
    for px in (320, 960, 1600):
        draw_thick_line(c, px - 240, 760, px, 560, (172, 188, 184, 255), thickness=18)
        draw_thick_line(c, px, 560, px + 240, 760, (172, 188, 184, 255), thickness=18)
    draw_placeholder_box(
        c,
        36,
        88,
        1884,
        1000,
        fill=(226, 234, 232, 0),
        border=(112, 138, 132, 255),
        accent=(156, 178, 172, 255),
        lines=[
            ("PLACEHOLDER", 6),
            ("PILL REFINING ARENA BG", 5),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def make_instructor_refine(path: pathlib.Path) -> None:
    """256x256 instructor channeling Qi behind the alchemy cauldron."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        24,
        20,
        232,
        244,
        fill=(232, 224, 198, 255),
        border=INK,
        accent=JADE,
        lines=[
            ("PLACEHOLDER", 2),
            ("INSTRUCTOR", 2),
            ("REFINING", 2),
        ],
        border_thickness=8,
    )
    # Robe shoulders & glowing channeling aura
    draw_ring(c, 128, 72, 34, 6, GOLD)
    draw_circle_filled(c, 128, 72, 24, (250, 238, 214, 255))
    draw_ring(c, 128, 72, 24, 4, INK)
    c.save_png(path)


def make_cauldron(path: pathlib.Path) -> None:
    """256x256 bronze wuxia alchemy cauldron / pill-refining pot."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    # Legs
    c.fill_rect(54, 196, 86, 238, BRONZE_DARK)
    c.stroke_rect(54, 196, 86, 238, INK, thickness=5)
    c.fill_rect(170, 196, 202, 238, BRONZE_DARK)
    c.stroke_rect(170, 196, 202, 238, INK, thickness=5)
    # Round cauldron belly
    draw_circle_filled(c, 128, 150, 82, INK)
    draw_circle_filled(c, 128, 150, 74, BRONZE)
    draw_ring(c, 128, 150, 56, 6, GOLD)
    # Rim & glowing jade-gold brew at top
    c.fill_rect(44, 68, 212, 98, BRONZE_DARK)
    c.stroke_rect(44, 68, 212, 98, INK, thickness=6)
    c.fill_rect(58, 56, 198, 76, GOLD_BRIGHT)
    c.stroke_rect(58, 56, 198, 76, JADE, thickness=5)
    c.fill_rect(64, 134, 192, 168, (255, 255, 255, 224))
    c.stroke_rect(64, 134, 192, 168, INK, thickness=3)
    c.draw_text(82, 144, "POT", INK, 2)
    c.save_png(path)


def make_herb(path: pathlib.Path, variant: int) -> None:
    """128x128 distinct spirit herb/ingredient icons (1..4)."""
    c = Canvas(128, 128, (0, 0, 0, 0))
    cx, cy = 64, 64
    if variant == 1:
        # Spirit Jade Leaf
        draw_circle_filled(c, cx, cy, 46, (108, 234, 174, 110))
        draw_thick_line(c, 28, 96, 100, 28, JADE_DARK, thickness=16)
        draw_circle_filled(c, 68, 58, 26, JADE)
        draw_ring(c, 68, 58, 26, 4, INK)
        draw_thick_line(c, 34, 92, 90, 36, GOLD_BRIGHT, thickness=5)
    elif variant == 2:
        # Golden Spirit Lotus
        draw_circle_filled(c, cx, cy, 46, (255, 232, 132, 110))
        for deg in range(0, 360, 60):
            ang = math.radians(deg)
            px = int(cx + math.cos(ang) * 24)
            py = int(cy + math.sin(ang) * 24)
            draw_circle_filled(c, px, py, 16, GOLD)
            draw_ring(c, px, py, 16, 3, INK)
        draw_circle_filled(c, cx, cy, 14, WHITE)
    elif variant == 3:
        # Ginseng Root
        draw_circle_filled(c, cx, cy, 46, (242, 196, 132, 100))
        c.fill_rect(48, 34, 80, 82, (214, 164, 102, 255))
        c.stroke_rect(48, 34, 80, 82, INK, thickness=4)
        draw_thick_line(c, 54, 80, 36, 104, (196, 142, 82, 255), thickness=10)
        draw_thick_line(c, 74, 80, 92, 104, (196, 142, 82, 255), thickness=10)
        draw_circle_filled(c, 64, 28, 12, JADE)
    else:
        # Spirit Pearl Berry
        draw_circle_filled(c, cx, cy, 46, (142, 224, 248, 110))
        draw_circle_filled(c, 50, 72, 18, CRIMSON)
        draw_ring(c, 50, 72, 18, 4, INK)
        draw_circle_filled(c, 78, 72, 18, CRIMSON)
        draw_ring(c, 78, 72, 18, 4, INK)
        draw_circle_filled(c, 64, 48, 18, GOLD)
        draw_ring(c, 64, 48, 18, 4, INK)
    c.save_png(path)


def make_portal(path: pathlib.Path, stage: int) -> None:
    """256x256 purple Qi teleport portal frames (1=opening, 2=swirling, 3=flash)."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    cx, cy = 128, 128
    if stage == 1:
        draw_ring(c, cx, cy, 78, 12, (146, 62, 208, 210))
        draw_circle_filled(c, cx, cy, 52, (72, 26, 112, 175))
        draw_circle_filled(c, cx, cy, 22, PURPLE_GLOW)
    elif stage == 2:
        draw_ring(c, cx, cy, 106, 14, PURPLE_GLOW)
        draw_circle_filled(c, cx, cy, 90, (92, 34, 142, 215))
        draw_ring(c, cx, cy, 62, 10, (238, 198, 255, 220))
        draw_circle_filled(c, cx, cy, 34, WHITE)
    else:
        draw_ring(c, cx, cy, 116, 16, GOLD_BRIGHT)
        draw_circle_filled(c, cx, cy, 96, (214, 150, 255, 225))
        draw_circle_filled(c, cx, cy, 56, WHITE)
    c.save_png(path)


def make_enemy_ground(path: pathlib.Path, frame: int) -> None:
    """256x256 slow jumping ground monster (1=crouch/hop prep, 2=mid-jump)."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    top_y = 62 if frame == 1 else 28
    bot_y = 238 if frame == 1 else 210
    draw_placeholder_box(
        c,
        28,
        top_y,
        228,
        bot_y,
        fill=(136, 56, 168, 255),
        border=INK,
        accent=PURPLE_GLOW,
        lines=[
            ("PLACEHOLDER", 2),
            ("GROUND", 3),
            ("HOPPER" if frame == 2 else "MONSTER", 2),
        ],
        border_thickness=10,
    )
    # Horns & fierce gold eyes
    draw_thick_line(c, 52, top_y + 12, 28, top_y - 22, GOLD, thickness=12)
    draw_thick_line(c, 204, top_y + 12, 228, top_y - 22, GOLD, thickness=12)
    c.fill_rect(76, top_y + 22, 112, top_y + 46, GOLD_BRIGHT)
    c.stroke_rect(76, top_y + 22, 112, top_y + 46, INK, thickness=4)
    c.fill_rect(144, top_y + 22, 180, top_y + 46, GOLD_BRIGHT)
    c.stroke_rect(144, top_y + 22, 180, top_y + 46, INK, thickness=4)
    c.save_png(path)


def make_enemy_flying(path: pathlib.Path, frame: int) -> None:
    """256x256 fast flying monster (1=wings up, 2=wings down)."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    wing_y = 32 if frame == 1 else 196
    # Swept bat/spirit wings
    draw_thick_line(c, 128, 126, 18, wing_y, PURPLE_DARK, thickness=26)
    draw_thick_line(c, 128, 126, 238, wing_y, PURPLE_DARK, thickness=26)
    draw_thick_line(c, 128, 126, 26, wing_y + (10 if frame == 1 else -10), CRIMSON, thickness=14)
    draw_thick_line(c, 128, 126, 230, wing_y + (10 if frame == 1 else -10), CRIMSON, thickness=14)
    # Compact fast body
    draw_circle_filled(c, 128, 128, 66, INK)
    draw_circle_filled(c, 128, 128, 58, CRIMSON)
    c.fill_rect(92, 102, 118, 124, GOLD_BRIGHT)
    c.fill_rect(138, 102, 164, 124, GOLD_BRIGHT)
    c.fill_rect(64, 146, 192, 178, (255, 255, 255, 232))
    c.stroke_rect(64, 146, 192, 178, INK, thickness=3)
    c.draw_text(74, 155, "FLYER", INK, 2)
    c.save_png(path)


def make_enemy_defeat(path: pathlib.Path) -> None:
    """256x256 monster banished/defeat burst."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    cx, cy = 128, 128
    draw_ring(c, cx, cy, 108, 12, GOLD_BRIGHT)
    for deg in range(0, 360, 45):
        ang = math.radians(deg)
        x0 = int(cx + math.cos(ang) * 32)
        y0 = int(cy + math.sin(ang) * 32)
        x1 = int(cx + math.cos(ang) * 102)
        y1 = int(cy + math.sin(ang) * 102)
        draw_thick_line(c, x0, y0, x1, y1, PURPLE_GLOW, thickness=12)
    draw_circle_filled(c, cx, cy, 42, WHITE)
    c.save_png(path)


def make_pill_success(path: pathlib.Path, stage: int) -> None:
    """384x384 purifying pill completion animation frames (1..3)."""
    c = Canvas(384, 384, (0, 0, 0, 0))
    cx, cy = 192, 192
    if stage == 1:
        draw_ring(c, cx, cy, 110, 14, GOLD_BRIGHT)
        draw_circle_filled(c, cx, cy, 74, (255, 240, 152, 180))
        draw_circle_filled(c, cx, cy, 46, JADE)
        draw_ring(c, cx, cy, 46, 6, WHITE)
    elif stage == 2:
        for deg in range(0, 360, 30):
            ang = math.radians(deg)
            x1 = int(cx + math.cos(ang) * 168)
            y1 = int(cy + math.sin(ang) * 168)
            draw_thick_line(c, cx, cy, x1, y1, GOLD_BRIGHT, thickness=10)
        draw_ring(c, cx, cy, 136, 14, GOLD)
        draw_circle_filled(c, cx, cy, 76, WHITE)
        draw_circle_filled(c, cx, cy, 62, JADE)
        draw_circle_filled(c, cx - 18, cy - 18, 18, WHITE)
    else:
        for deg in range(0, 360, 24):
            ang = math.radians(deg)
            x1 = int(cx + math.cos(ang) * 180)
            y1 = int(cy + math.sin(ang) * 180)
            draw_thick_line(c, cx, cy, x1, y1, GOLD_BRIGHT, thickness=12)
        draw_ring(c, cx, cy, 156, 16, WHITE)
        draw_circle_filled(c, cx, cy, 94, GOLD)
        draw_circle_filled(c, cx, cy, 78, JADE)
        draw_ring(c, cx, cy, 78, 8, INK)
        draw_circle_filled(c, cx - 22, cy - 22, 22, WHITE)
        c.fill_rect(64, 294, 320, 344, (255, 255, 255, 240))
        c.stroke_rect(64, 294, 320, 344, INK, thickness=5)
        c.draw_text(82, 310, "PURIFYING PILL!", INK, 2)
    c.save_png(path)


def make_heart(path: pathlib.Path, filled: bool) -> None:
    """128x128 instructor heart icon (full crimson heart or empty/lost heart)."""
    c = Canvas(128, 128, (0, 0, 0, 0))
    fill_col = CRIMSON if filled else (72, 74, 84, 210)
    inner_col = (242, 108, 98, 255) if filled else (106, 108, 118, 200)
    # Build crisp chunky heart from two upper lobes + lower triangle
    draw_circle_filled(c, 42, 46, 30, INK)
    draw_circle_filled(c, 86, 46, 30, INK)
    for row in range(52, 114):
        u = (row - 52) / 62.0
        half_w = int(round((1.0 - u) * 56))
        c.fill_rect(64 - half_w, row, 64 + half_w + 1, row + 1, INK)

    draw_circle_filled(c, 42, 46, 23, fill_col)
    draw_circle_filled(c, 86, 46, 23, fill_col)
    for row in range(52, 104):
        u = (row - 52) / 52.0
        half_w = int(round((1.0 - u) * 46))
        c.fill_rect(64 - half_w, row, 64 + half_w + 1, row + 1, fill_col)

    if filled:
        # Glossy highlight on left lobe
        draw_circle_filled(c, 36, 40, 8, inner_col)
        draw_circle_filled(c, 34, 37, 4, WHITE)
    else:
        # Crack line through empty heart
        draw_thick_line(c, 64, 34, 56, 62, INK, thickness=6)
        draw_thick_line(c, 56, 62, 70, 82, INK, thickness=6)
        draw_thick_line(c, 70, 82, 62, 100, INK, thickness=6)
    c.save_png(path)


def make_title_card(path: pathlib.Path) -> None:
    """800x600 placeholder title card for Stage 7 Pill-Refining Defense."""
    c = Canvas(800, 600, (226, 236, 232, 255))
    draw_placeholder_box(
        c,
        20,
        20,
        780,
        580,
        fill=(214, 234, 226, 255),
        border=INK,
        accent=PURPLE_MID,
        lines=[
            ("PLACEHOLDER", 5),
            ("PILL DEFENSE WAVES", 4),
            ("TITLE CARD (800X600)", 3),
        ],
        border_thickness=10,
    )
    c.save_png(path)


def make_menu_icon(path: pathlib.Path) -> None:
    """400x300 placeholder menu icon for Stage 7 Pill-Refining Defense."""
    c = Canvas(400, 300, (226, 236, 232, 255))
    draw_placeholder_box(
        c,
        12,
        12,
        388,
        288,
        fill=(214, 234, 226, 255),
        border=INK,
        accent=PURPLE_MID,
        lines=[
            ("PLACEHOLDER", 3),
            ("PILL WAVES", 3),
            ("MENU ICON", 3),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def generate_all(art_dir: pathlib.Path, force: bool = False) -> list[pathlib.Path]:
    targets = [
        (art_dir / "background" / "waves_arena_bg.png", make_waves_bg),
        (art_dir / "objects" / "waves_instructor_refine.png", make_instructor_refine),
        (art_dir / "objects" / "waves_cauldron.png", make_cauldron),
        (art_dir / "objects" / "waves_herb_01.png", lambda p: make_herb(p, 1)),
        (art_dir / "objects" / "waves_herb_02.png", lambda p: make_herb(p, 2)),
        (art_dir / "objects" / "waves_herb_03.png", lambda p: make_herb(p, 3)),
        (art_dir / "objects" / "waves_herb_04.png", lambda p: make_herb(p, 4)),
        (art_dir / "objects" / "waves_portal_01.png", lambda p: make_portal(p, 1)),
        (art_dir / "objects" / "waves_portal_02.png", lambda p: make_portal(p, 2)),
        (art_dir / "objects" / "waves_portal_03.png", lambda p: make_portal(p, 3)),
        (art_dir / "objects" / "waves_enemy_ground_01.png", lambda p: make_enemy_ground(p, 1)),
        (art_dir / "objects" / "waves_enemy_ground_02.png", lambda p: make_enemy_ground(p, 2)),
        (art_dir / "objects" / "waves_enemy_flying_01.png", lambda p: make_enemy_flying(p, 1)),
        (art_dir / "objects" / "waves_enemy_flying_02.png", lambda p: make_enemy_flying(p, 2)),
        (art_dir / "objects" / "waves_enemy_defeat.png", make_enemy_defeat),
        (art_dir / "objects" / "waves_pill_success_01.png", lambda p: make_pill_success(p, 1)),
        (art_dir / "objects" / "waves_pill_success_02.png", lambda p: make_pill_success(p, 2)),
        (art_dir / "objects" / "waves_pill_success_03.png", lambda p: make_pill_success(p, 3)),
        (art_dir / "objects" / "waves_heart_full.png", lambda p: make_heart(p, True)),
        (art_dir / "objects" / "waves_heart_empty.png", lambda p: make_heart(p, False)),
        (art_dir / "ui" / "pod_arena_waves_title_card.png", make_title_card),
        (art_dir / "ui" / "pod_arena_waves_icon.png", make_menu_icon),
    ]
    written: list[pathlib.Path] = []
    for path, fn in targets:
        if force or not path.exists():
            path.parent.mkdir(parents=True, exist_ok=True)
            fn(path)
            written.append(path)
    return written


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Generate Stage 7 Arena Waves (Pill Refining) placeholder PNGs under game/art/."
    )
    parser.add_argument("--force", action="store_true", help="Overwrite existing art PNGs.")
    args = parser.parse_args()

    art_dir = TOOLS_DIR.parent / "art"
    written = generate_all(art_dir, force=args.force)
    for p in written:
        print(f"Wrote {p.relative_to(TOOLS_DIR.parent.parent)}")
    if not written:
        print("All Arena Waves placeholder PNGs already exist (pass --force to overwrite).")


if __name__ == "__main__":
    main()
