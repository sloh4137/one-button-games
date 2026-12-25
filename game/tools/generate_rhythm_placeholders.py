#!/usr/bin/env python3
"""Generate unmistakable placeholder art PNGs under game/art/ for Cutting Logs (G8).

Run from repo root:
    python3 game/tools/generate_rhythm_placeholders.py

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


def make_bg(path: pathlib.Path) -> None:
    """1280x720 pod sub-window dojo/training yard placeholder background."""
    c = Canvas(1280, 720, (244, 240, 232, 255))
    c.draw_grid(64, (230, 225, 214, 255))
    draw_placeholder_box(
        c,
        16,
        16,
        1264,
        704,
        fill=(242, 238, 228, 255),
        border=(148, 144, 134, 255),
        accent=(188, 184, 174, 255),
        lines=[
            ("PLACEHOLDER", 5),
            ("CUTTING LOGS DOJO BG", 4),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def make_lane(path: pathlib.Path) -> None:
    """1024x160 light neutral lane strip (modulated with player color in-game)."""
    c = Canvas(1024, 160, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        6,
        6,
        1018,
        154,
        fill=(248, 248, 248, 255),
        border=(92, 92, 98, 255),
        accent=(182, 182, 188, 255),
        lines=[
            ("PLACEHOLDER - PLAYER LANE", 3),
        ],
        border_thickness=6,
    )
    c.save_png(path)


def make_block(path: pathlib.Path) -> None:
    """256x256 wooden chopping block placeholder."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        18,
        56,
        238,
        244,
        fill=(196, 148, 98, 255),
        border=INK,
        accent=(126, 86, 48, 255),
        lines=[
            ("PLACEHOLDER", 2),
            ("BLOCK", 3),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def make_hit_zone(path: pathlib.Path) -> None:
    """256x256 white-ring target zone (tinted by player color in-game)."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    c.stroke_rect(14, 14, 242, 242, INK, thickness=12)
    c.stroke_rect(26, 26, 230, 230, WHITE, thickness=10)
    c.stroke_rect(42, 42, 214, 214, (220, 220, 224, 255), thickness=4, dash=12)
    c.save_png(path)


def make_log(path: pathlib.Path) -> None:
    """256x160 wood log (white/light-gray fill so modulate tints to player color!)."""
    c = Canvas(256, 160, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        10,
        14,
        246,
        146,
        fill=(244, 244, 244, 255),
        border=INK,
        accent=(172, 172, 178, 255),
        lines=[
            ("PLACEHOLDER", 2),
            ("LOG", 4),
        ],
        border_thickness=10,
    )
    c.save_png(path)


def make_log_half(path: pathlib.Path) -> None:
    """160x160 sliced half-log (white/light-gray fill for player color tinting)."""
    c = Canvas(160, 160, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        10,
        18,
        150,
        142,
        fill=(242, 242, 242, 255),
        border=INK,
        accent=(168, 168, 174, 255),
        lines=[
            ("CUT", 3),
            ("LOG", 3),
        ],
        border_thickness=8,
    )
    c.save_png(path)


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


def make_bomb(path: pathlib.Path) -> None:
    """256x256 unmistakably distinct dark bomb with bright red danger border."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    # Fuse nub at top
    c.fill_rect(112, 8, 144, 48, (236, 168, 56, 255))
    c.stroke_rect(112, 8, 144, 48, INK, thickness=6)
    draw_placeholder_box(
        c,
        18,
        42,
        238,
        242,
        fill=(52, 48, 56, 255),
        border=(226, 62, 52, 255),
        accent=(246, 186, 62, 255),
        lines=[
            ("PLACEHOLDER", 2),
            ("BOMB", 4),
            ("-1 PT", 2),
        ],
        border_thickness=10,
    )
    c.save_png(path)


def make_explosion(path: pathlib.Path) -> None:
    """320x320 bomb explosion burst placeholder."""
    c = Canvas(320, 320, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        16,
        16,
        304,
        304,
        fill=(246, 108, 64, 245),
        border=(255, 224, 96, 255),
        accent=INK,
        lines=[
            ("PLACEHOLDER", 3),
            ("BOOM -1", 4),
        ],
        border_thickness=12,
    )
    c.save_png(path)


def make_slash(path: pathlib.Path) -> None:
    """256x256 bright sword slash arc placeholder (tintable)."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    # Bold curved crescent strokes
    draw_thick_line(c, 34, 212, 212, 34, INK, thickness=34)
    draw_thick_line(c, 38, 208, 208, 38, WHITE, thickness=22)
    draw_thick_line(c, 64, 222, 222, 64, (220, 232, 246, 220), thickness=10)
    c.save_png(path)


def make_npc_idle(path: pathlib.Path) -> None:
    """256x384 NPC thrower standing ready on the right of each pod."""
    c = Canvas(256, 384, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        16,
        16,
        240,
        368,
        fill=(146, 174, 206, 255),
        border=INK,
        accent=(76, 104, 138, 255),
        lines=[
            ("PLACEHOLDER", 2),
            ("NPC", 4),
            ("THROWER", 3),
            ("IDLE", 3),
        ],
        border_thickness=10,
    )
    c.save_png(path)


def make_npc_throw(path: pathlib.Path) -> None:
    """256x384 NPC thrower active tossing pose."""
    c = Canvas(256, 384, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        16,
        16,
        240,
        368,
        fill=(238, 192, 104, 255),
        border=INK,
        accent=(166, 106, 36, 255),
        lines=[
            ("PLACEHOLDER", 2),
            ("NPC", 4),
            ("THROW", 3),
        ],
        border_thickness=10,
    )
    c.save_png(path)


def make_title_card(path: pathlib.Path) -> None:
    """800x600 placeholder title card for Cutting Logs."""
    c = Canvas(800, 600, (244, 240, 232, 255))
    draw_placeholder_box(
        c,
        20,
        20,
        780,
        580,
        fill=(238, 224, 202, 255),
        border=INK,
        accent=(186, 114, 58, 255),
        lines=[
            ("PLACEHOLDER", 5),
            ("CUTTING LOGS", 5),
            ("TITLE CARD (800X600)", 3),
        ],
        border_thickness=10,
    )
    c.save_png(path)


def make_menu_icon(path: pathlib.Path) -> None:
    """400x300 placeholder menu icon for Cutting Logs."""
    c = Canvas(400, 300, (244, 240, 232, 255))
    draw_placeholder_box(
        c,
        12,
        12,
        388,
        288,
        fill=(242, 224, 194, 255),
        border=INK,
        accent=(194, 112, 52, 255),
        lines=[
            ("PLACEHOLDER", 3),
            ("CUTTING LOGS", 3),
            ("MENU ICON", 3),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def make_center_art(path: pathlib.Path) -> None:
    """1280x720 placeholder art for the center cell of the pod split-screen grid."""
    c = Canvas(1280, 720, (244, 240, 232, 255))
    draw_placeholder_box(
        c,
        24,
        24,
        1256,
        696,
        fill=(232, 222, 204, 255),
        border=INK,
        accent=(176, 106, 52, 255),
        lines=[
            ("PLACEHOLDER", 6),
            ("CUTTING LOGS", 6),
            ("CENTER ART (1280X720)", 4),
        ],
        border_thickness=12,
    )
    c.save_png(path)


def generate_all(art_dir: pathlib.Path, force: bool = False) -> list[pathlib.Path]:
    targets = [
        (art_dir / "background" / "cutting_logs_bg.png", make_bg),
        (art_dir / "objects" / "cutting_logs_lane.png", make_lane),
        (art_dir / "objects" / "cutting_logs_block.png", make_block),
        (art_dir / "objects" / "cutting_logs_hit_zone.png", make_hit_zone),
        (art_dir / "objects" / "cutting_logs_log.png", make_log),
        (art_dir / "objects" / "cutting_logs_log_half.png", make_log_half),
        (art_dir / "objects" / "cutting_logs_bomb.png", make_bomb),
        (art_dir / "objects" / "cutting_logs_explosion.png", make_explosion),
        (art_dir / "objects" / "cutting_logs_slash.png", make_slash),
        (art_dir / "objects" / "cutting_logs_npc_idle.png", make_npc_idle),
        (art_dir / "objects" / "cutting_logs_npc_throw.png", make_npc_throw),
        (art_dir / "ui" / "cutting_logs_title_card.png", make_title_card),
        (art_dir / "ui" / "cutting_logs_icon.png", make_menu_icon),
        (art_dir / "ui" / "cutting_logs_center_art.png", make_center_art),
    ]
    written: list[pathlib.Path] = []
    for path, fn in targets:
        if force or not path.exists():
            fn(path)
            written.append(path)
    return written


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate Cutting Logs placeholder PNGs under game/art/.")
    parser.add_argument("--force", action="store_true", help="Overwrite existing art PNGs.")
    args = parser.parse_args()

    art_dir = TOOLS_DIR.parent / "art"
    written = generate_all(art_dir, force=args.force)
    for p in written:
        print(f"Wrote {p.relative_to(TOOLS_DIR.parent.parent)}")
    if not written:
        print("All Cutting Logs placeholder PNGs already exist (use --force to overwrite).")


if __name__ == "__main__":
    main()
