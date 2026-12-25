#!/usr/bin/env python3
"""Generate boxy placeholder art PNGs under game/art/ for Runner Rows (G7).

Run from repo root:
    python3 game/tools/generate_runner_placeholders.py

By default existing files are preserved so your hand-drawn Procreate art is
never overwritten. Pass --force to regenerate placeholders.
"""

from __future__ import annotations

import argparse
import pathlib
import sys

# Reuse the stdlib-only Canvas PNG writer from generate_templates.py
TOOLS_DIR = pathlib.Path(__file__).resolve().parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from generate_templates import Canvas, RGBA


INK: RGBA = (32, 34, 42, 255)
WHITE: RGBA = (255, 255, 255, 255)
LABEL_BG: RGBA = (255, 255, 255, 232)


def draw_centered_text(c: Canvas, cy: int, text: str, color: RGBA, scale: int) -> None:
    text_w = max(0, len(text) * 6 * scale - scale)
    text_h = 7 * scale
    x = (c.width - text_w) // 2
    y = cy - text_h // 2
    c.draw_text(x, y, text, color, scale)


def draw_placeholder_box(
    c: Canvas,
    x0: int,
    y0: int,
    x1: int,
    y1: int,
    fill: RGBA,
    border: RGBA,
    accent: RGBA,
    lines: list[tuple[str, int]],
    border_thickness: int = 8,
) -> None:
    """Draws a crisp placeholder box with corner ticks, cross-guides, and text."""
    c.fill_rect(x0, y0, x1, y1, fill)

    # Subtle inner inset dashed box so it clearly reads as a placeholder frame
    inset = max(12, border_thickness + 8)
    if (x1 - x0) > inset * 3 and (y1 - y0) > inset * 3:
        c.stroke_rect(x0 + inset, y0 + inset, x1 - inset, y1 - inset, accent, thickness=3, dash=12)

    # Subtle diagonal corner brackets
    c.stroke_rect(x0, y0, x1, y1, border, thickness=border_thickness)

    # Stacked centered text lines inside a readable pill
    line_heights = [7 * sc for _, sc in lines]
    gap = 12
    total_h = sum(line_heights) + gap * max(0, len(lines) - 1)
    max_w = max((len(txt) * 6 * sc - sc for txt, sc in lines), default=0)
    pad_x = 18
    pad_y = 14
    cx = (x0 + x1) // 2
    cy = (y0 + y1) // 2

    pill_x0 = max(x0 + border_thickness + 4, cx - max_w // 2 - pad_x)
    pill_x1 = min(x1 - border_thickness - 4, cx + max_w // 2 + pad_x)
    pill_y0 = max(y0 + border_thickness + 4, cy - total_h // 2 - pad_y)
    pill_y1 = min(y1 - border_thickness - 4, cy + total_h // 2 + pad_y)
    c.fill_rect(pill_x0, pill_y0, pill_x1, pill_y1, LABEL_BG)
    c.stroke_rect(pill_x0, pill_y0, pill_x1, pill_y1, border, thickness=3)

    cur_y = cy - total_h // 2
    for txt, sc in lines:
        lh = 7 * sc
        draw_centered_text(c, cur_y + lh // 2, txt, border, sc)
        cur_y += lh + gap


def make_obstacle_low(path: pathlib.Path) -> None:
    """256x224 placeholder box for LOW jump obstacle (tap to clear)."""
    c = Canvas(256, 224, (0, 0, 0, 0))
    fill: RGBA = (232, 168, 104, 255)     # Warm caramel/amber
    accent: RGBA = (176, 102, 42, 255)
    draw_placeholder_box(
        c,
        8,
        8,
        248,
        220,
        fill=fill,
        border=INK,
        accent=accent,
        lines=[
            ("PLACEHOLDER", 3),
            ("LOW JUMP", 3),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def make_obstacle_high(path: pathlib.Path) -> None:
    """256x432 placeholder box for HIGH jump obstacle (hold to clear)."""
    c = Canvas(256, 432, (0, 0, 0, 0))
    fill: RGBA = (206, 88, 96, 255)       # Bold coral/crimson
    accent: RGBA = (138, 38, 48, 255)
    draw_placeholder_box(
        c,
        8,
        8,
        248,
        428,
        fill=fill,
        border=INK,
        accent=accent,
        lines=[
            ("PLACEHOLDER", 3),
            ("HIGH JUMP", 3),
            ("(HOLD)", 2),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def make_runner_row_bg(path: pathlib.Path) -> None:
    """1280x720 tileable placeholder box background for Runner Rows lanes."""
    c = Canvas(1280, 720, (244, 241, 233, 255))
    c.draw_grid(64, (230, 226, 216, 255))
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
            ("PLACEHOLDER", 6),
            ("RUNNER ROW BACKGROUND", 4),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def make_runner_ground(path: pathlib.Path) -> None:
    """1280x180 tileable placeholder box ground strip for Runner Rows lanes."""
    c = Canvas(1280, 180, (222, 215, 198, 255))
    # Subtle vertical tile seams so scrolling speed reads immediately
    for x in range(0, 1280, 160):
        c.vline(x, 0, 180, (192, 184, 166, 255), thickness=4)
    # Thick dark ink ground line across the top edge
    c.hline(0, 1280, 6, INK, thickness=12)
    draw_placeholder_box(
        c,
        24,
        24,
        1256,
        164,
        fill=(216, 208, 190, 255),
        border=(96, 92, 84, 255),
        accent=(156, 148, 132, 255),
        lines=[
            ("PLACEHOLDER - GROUND STRIP", 4),
        ],
        border_thickness=6,
    )
    c.save_png(path)


def make_title_card(path: pathlib.Path) -> None:
    """800x600 placeholder title card box for Runner Rows."""
    c = Canvas(800, 600, (244, 240, 232, 255))
    draw_placeholder_box(
        c,
        20,
        20,
        780,
        580,
        fill=(216, 230, 242, 255),
        border=INK,
        accent=(77, 114, 152, 255),
        lines=[
            ("PLACEHOLDER", 5),
            ("RUNNER ROWS", 5),
            ("TITLE CARD (800X600)", 3),
        ],
        border_thickness=10,
    )
    c.save_png(path)


def make_menu_icon(path: pathlib.Path) -> None:
    """400x300 placeholder menu icon box for Runner Rows."""
    c = Canvas(400, 300, (244, 240, 232, 255))
    draw_placeholder_box(
        c,
        12,
        12,
        388,
        288,
        fill=(224, 236, 218, 255),
        border=INK,
        accent=(76, 159, 80, 255),
        lines=[
            ("PLACEHOLDER", 4),
            ("RUNNER ROWS", 3),
            ("MENU ICON", 3),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def generate_all(art_dir: pathlib.Path, force: bool = False) -> list[pathlib.Path]:
    targets = [
        (art_dir / "objects" / "runner_obstacle_low.png", make_obstacle_low),
        (art_dir / "objects" / "runner_obstacle_high.png", make_obstacle_high),
        (art_dir / "background" / "runner_row_bg.png", make_runner_row_bg),
        (art_dir / "background" / "runner_ground.png", make_runner_ground),
        (art_dir / "ui" / "runner_rows_title_card.png", make_title_card),
        (art_dir / "ui" / "runner_rows_icon.png", make_menu_icon),
    ]
    written: list[pathlib.Path] = []
    for path, fn in targets:
        if force or not path.exists():
            fn(path)
            written.append(path)
    return written


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate Runner Rows placeholder PNGs under game/art/.")
    parser.add_argument("--force", action="store_true", help="Overwrite existing art PNGs.")
    args = parser.parse_args()

    art_dir = TOOLS_DIR.parent / "art"
    written = generate_all(art_dir, force=args.force)
    for p in written:
        print(f"Wrote {p.relative_to(TOOLS_DIR.parent.parent)}")
    if not written:
        print("All Runner Rows placeholder PNGs already exist (use --force to overwrite).")


if __name__ == "__main__":
    main()
