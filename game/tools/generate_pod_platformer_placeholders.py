#!/usr/bin/env python3
"""Generate unmistakable placeholder art PNGs under game/art/ for G11 Pod Platformer & Target Arena.

Run from repo root:
    python3 game/tools/generate_pod_platformer_placeholders.py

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


INK: RGBA = (30, 32, 40, 255)
WHITE: RGBA = (255, 255, 255, 255)
GOLD: RGBA = (236, 186, 52, 255)
GOLD_BRIGHT: RGBA = (255, 236, 148, 255)
CRIMSON: RGBA = (206, 58, 44, 255)
CRIMSON_DARK: RGBA = (146, 36, 30, 255)
JADE: RGBA = (78, 178, 138, 255)
QI_CYAN: RGBA = (108, 224, 242, 255)
QI_DEEP: RGBA = (48, 142, 192, 255)
WOOD_FILL: RGBA = (176, 128, 82, 255)
WOOD_DARK: RGBA = (118, 78, 46, 255)
STONE_FILL: RGBA = (152, 148, 140, 255)
STONE_DARK: RGBA = (98, 94, 88, 255)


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


def draw_circle_filled(c: Canvas, cx: int, cy: int, radius: int, color: RGBA) -> None:
    r2 = radius * radius
    x0 = max(0, cx - radius)
    x1 = min(c.width, cx + radius + 1)
    y0 = max(0, cy - radius)
    y1 = min(c.height, cy + radius + 1)
    for y in range(y0, y1):
        dy = y - cy
        dy2 = dy * dy
        for x in range(x0, x1):
            dx = x - cx
            if dx * dx + dy2 <= r2:
                c.blend_pixel(x, y, color)


def draw_ring(c: Canvas, cx: int, cy: int, outer_r: int, thickness: int, color: RGBA) -> None:
    inner_r = max(0, outer_r - thickness)
    r_out2 = outer_r * outer_r
    r_in2 = inner_r * inner_r
    x0 = max(0, cx - outer_r)
    x1 = min(c.width, cx + outer_r + 1)
    y0 = max(0, cy - outer_r)
    y1 = min(c.height, cy + outer_r + 1)
    for y in range(y0, y1):
        dy = y - cy
        dy2 = dy * dy
        for x in range(x0, x1):
            dx = x - cx
            d2 = dx * dx + dy2
            if r_in2 <= d2 <= r_out2:
                c.blend_pixel(x, y, color)


def make_arena_bg(path: pathlib.Path) -> None:
    """1920x1080 wuxia training courtyard arena backdrop placeholder."""
    c = Canvas(1920, 1080, (238, 232, 218, 255))
    c.draw_grid(96, (224, 216, 200, 255))
    # Distant courtyard wall & pavilion roof silhouette band
    c.fill_rect(0, 740, 1920, 1080, (224, 214, 196, 255))
    c.hline(0, 1920, 740, (172, 158, 138, 255), thickness=6)
    for px in (240, 960, 1680):
        draw_thick_line(c, px - 220, 740, px, 590, (186, 174, 156, 255), thickness=16)
        draw_thick_line(c, px, 590, px + 220, 740, (186, 174, 156, 255), thickness=16)
    draw_placeholder_box(
        c,
        36,
        88,
        1884,
        1000,
        fill=(238, 232, 218, 0),
        border=(152, 138, 118, 255),
        accent=(188, 176, 156, 255),
        lines=[
            ("PLACEHOLDER", 6),
            ("POD ARENA COURTYARD BG", 5),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def make_lion_vehicle(path: pathlib.Path) -> None:
    """512x288 slightly transparent Chinese lion dance costume overlay (facing right)."""
    c = Canvas(512, 288, (0, 0, 0, 0))
    # Translucent crimson body cloak (~56% alpha so all 4 characters show clearly underneath)
    c.fill_rect(26, 56, 366, 254, (206, 58, 44, 144))
    c.stroke_rect(26, 56, 366, 254, (236, 186, 52, 230), thickness=10)
    # Dashed inner border showing translucent costume overlay
    c.stroke_rect(44, 74, 348, 236, (255, 236, 168, 190), thickness=4, dash=14)
    # Gold mane scallops along spine
    for mx in (56, 124, 192, 260):
        c.fill_rect(mx, 34, mx + 44, 62, (242, 194, 58, 210))
        c.stroke_rect(mx, 34, mx + 44, 62, (30, 32, 40, 220), thickness=4)
    # Tail tuft on left
    draw_thick_line(c, 26, 128, 8, 92, (242, 194, 58, 230), thickness=14)
    # Lion head on right (~66% alpha, bold eyes & snout)
    c.fill_rect(344, 24, 492, 246, (218, 66, 48, 168))
    c.stroke_rect(344, 24, 492, 246, (236, 186, 52, 240), thickness=10)
    # Horn / forehead gem
    c.fill_rect(402, 8, 438, 34, (255, 224, 92, 235))
    c.stroke_rect(402, 8, 438, 34, INK, thickness=4)
    # Big expressive lion eye
    c.fill_rect(408, 66, 466, 118, (255, 252, 236, 235))
    c.stroke_rect(408, 66, 466, 118, INK, thickness=6)
    c.fill_rect(434, 80, 456, 106, INK)
    # Golden jaw / mouth accent
    c.fill_rect(396, 166, 484, 218, (246, 206, 86, 196))
    c.stroke_rect(396, 166, 484, 218, INK, thickness=5)
    # Small subtle top banner label so it's unmistakably placeholder while keeping center clear
    c.fill_rect(86, 78, 316, 118, (255, 255, 255, 196))
    c.stroke_rect(86, 78, 316, 118, INK, thickness=3)
    c.draw_text(104, 88, "LION OVERLAY", INK, 2)
    c.save_png(path)


def make_lion_stunned(path: pathlib.Path) -> None:
    """512x288 slightly transparent slumped/dizzy Chinese lion dance overlay when stunned."""
    c = Canvas(512, 288, (0, 0, 0, 0))
    # Lower, slumped silhouette (~58% alpha, cooler desaturated violet-crimson tint)
    c.fill_rect(22, 104, 372, 266, (162, 68, 96, 148))
    c.stroke_rect(22, 104, 372, 266, (218, 174, 86, 220), thickness=10)
    c.fill_rect(350, 90, 496, 262, (176, 74, 104, 168))
    c.stroke_rect(350, 90, 496, 262, (218, 174, 86, 230), thickness=10)
    # Dizzy X eye
    c.fill_rect(408, 122, 466, 172, (255, 250, 236, 235))
    c.stroke_rect(408, 122, 466, 172, INK, thickness=5)
    draw_thick_line(c, 418, 132, 456, 162, INK, thickness=7)
    draw_thick_line(c, 456, 132, 418, 162, INK, thickness=7)
    # Label pill
    c.fill_rect(90, 126, 312, 166, (255, 246, 212, 210))
    c.stroke_rect(90, 126, 312, 166, INK, thickness=3)
    c.draw_text(118, 136, "STUNNED!", CRIMSON_DARK, 2)
    c.save_png(path)


def make_platform(path: pathlib.Path) -> None:
    """512x96 elevated wooden/stone wuxia courtyard platform."""
    c = Canvas(512, 96, (0, 0, 0, 0))
    draw_placeholder_box(
        c,
        6,
        6,
        506,
        90,
        fill=WOOD_FILL,
        border=INK,
        accent=WOOD_DARK,
        lines=[("PLACEHOLDER PLATFORM", 2)],
        border_thickness=6,
    )
    c.hline(12, 500, 18, (222, 178, 124, 255), thickness=6)
    c.save_png(path)


def make_ground(path: pathlib.Path) -> None:
    """1920x96 courtyard stone ground floor strip."""
    c = Canvas(1920, 96, STONE_FILL)
    c.hline(0, 1920, 4, INK, thickness=8)
    c.hline(0, 1920, 14, (198, 194, 186, 255), thickness=6)
    for gx in range(0, 1920, 160):
        c.vline(gx, 16, 96, STONE_DARK, thickness=4)
    draw_placeholder_box(
        c,
        580,
        24,
        1340,
        84,
        fill=(152, 148, 140, 0),
        border=INK,
        accent=STONE_DARK,
        lines=[("PLACEHOLDER COURTYARD GROUND", 2)],
        border_thickness=4,
    )
    c.save_png(path)


def make_sword_idle(path: pathlib.Path) -> None:
    """256x96 floating wuxia sword pointing right (hilt left, sharp tip right)."""
    c = Canvas(256, 96, (0, 0, 0, 0))
    # Pommel & wrapped hilt
    draw_circle_filled(c, 18, 48, 10, GOLD)
    c.fill_rect(22, 40, 62, 56, (150, 74, 48, 255))
    c.stroke_rect(22, 40, 62, 56, INK, thickness=4)
    # Crossguard
    c.fill_rect(60, 18, 80, 78, GOLD)
    c.stroke_rect(60, 18, 80, 78, INK, thickness=5)
    # Glowing pale jade/steel blade
    c.fill_rect(80, 34, 208, 62, (236, 248, 252, 255))
    c.stroke_rect(80, 34, 208, 62, INK, thickness=5)
    c.hline(84, 204, 48, QI_CYAN, thickness=5)
    # Sharp tip pointing right
    draw_thick_line(c, 204, 36, 246, 48, INK, thickness=10)
    draw_thick_line(c, 204, 60, 246, 48, INK, thickness=10)
    draw_thick_line(c, 200, 42, 236, 48, WHITE, thickness=6)
    draw_thick_line(c, 200, 54, 236, 48, WHITE, thickness=6)
    c.save_png(path)


def make_sword_shoot(path: pathlib.Path, frame_idx: int) -> None:
    """256x96 sword shooting forward animation frame (1 or 2) with bright Qi speed trail."""
    c = Canvas(256, 96, (0, 0, 0, 0))
    # Trailing Qi wind streaks behind the sword
    streak_col = GOLD_BRIGHT if frame_idx == 1 else QI_CYAN
    c.fill_rect(6, 26, 138, 70, (streak_col[0], streak_col[1], streak_col[2], 125))
    draw_thick_line(c, 10, 22, 170, 34, streak_col, thickness=8)
    draw_thick_line(c, 10, 74, 170, 62, streak_col, thickness=8)
    if frame_idx == 1:
        draw_ring(c, 74, 48, 36, 8, GOLD_BRIGHT)
    else:
        draw_thick_line(c, 4, 48, 120, 48, WHITE, thickness=10)
    # Forward-shifted blazing blade
    c.fill_rect(76, 22, 92, 74, GOLD)
    c.stroke_rect(76, 22, 92, 74, INK, thickness=4)
    c.fill_rect(92, 34, 214, 62, WHITE)
    c.stroke_rect(92, 34, 214, 62, INK, thickness=5)
    c.hline(96, 210, 48, streak_col, thickness=6)
    draw_thick_line(c, 210, 36, 250, 48, INK, thickness=10)
    draw_thick_line(c, 210, 60, 250, 48, INK, thickness=10)
    draw_thick_line(c, 206, 42, 242, 48, WHITE, thickness=6)
    draw_thick_line(c, 206, 54, 242, 48, WHITE, thickness=6)
    c.save_png(path)


def make_sword_qi_frame(path: pathlib.Path, stage: int) -> None:
    """192x192 Qi forming animation frames (1=wisps, 2=condensing swirl, 3=sword silhouette)."""
    c = Canvas(192, 192, (0, 0, 0, 0))
    cx, cy = 96, 96
    if stage == 1:
        draw_ring(c, cx, cy, 62, 7, (108, 224, 242, 165))
        draw_circle_filled(c, cx, cy, 20, (108, 224, 242, 190))
        for deg in (0, 120, 240):
            ang = math.radians(deg)
            ox = int(cx + math.cos(ang) * 56)
            oy = int(cy + math.sin(ang) * 56)
            draw_circle_filled(c, ox, oy, 12, (200, 248, 255, 220))
    elif stage == 2:
        draw_ring(c, cx, cy, 56, 10, (78, 198, 232, 215))
        draw_ring(c, cx, cy, 38, 8, (206, 250, 255, 220))
        draw_circle_filled(c, cx, cy, 26, (236, 252, 255, 235))
        draw_thick_line(c, 36, 96, 156, 96, (108, 224, 242, 200), thickness=12)
    else:
        draw_ring(c, cx, cy, 68, 8, (255, 236, 148, 225))
        draw_circle_filled(c, cx, cy, 42, (108, 224, 242, 145))
        # Glowing sword outline nearly formed
        c.fill_rect(26, 84, 146, 108, (236, 252, 255, 240))
        c.stroke_rect(26, 84, 146, 108, QI_DEEP, thickness=5)
        c.fill_rect(54, 64, 70, 128, (255, 236, 148, 240))
        draw_thick_line(c, 144, 86, 174, 96, WHITE, thickness=10)
        draw_thick_line(c, 144, 106, 174, 96, WHITE, thickness=10)
    c.save_png(path)


def make_target_idle(path: pathlib.Path) -> None:
    """256x256 active circular wuxia bullseye target."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    cx, cy = 128, 128
    draw_circle_filled(c, cx, cy, 112, INK)
    draw_circle_filled(c, cx, cy, 102, CRIMSON)
    draw_circle_filled(c, cx, cy, 76, WHITE)
    draw_circle_filled(c, cx, cy, 50, CRIMSON)
    draw_circle_filled(c, cx, cy, 24, GOLD)
    draw_ring(c, cx, cy, 76, 4, INK)
    draw_ring(c, cx, cy, 50, 4, INK)
    draw_ring(c, cx, cy, 24, 4, INK)
    c.fill_rect(34, 204, 222, 242, (255, 255, 255, 232))
    c.stroke_rect(34, 204, 222, 242, INK, thickness=4)
    c.draw_text(48, 216, "TARGET", INK, 2)
    c.save_png(path)


def make_target_form(path: pathlib.Path, stage: int) -> None:
    """256x256 target forming animation frames (1=ring, 2=growing core, 3=near full)."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    cx, cy = 128, 128
    if stage == 1:
        draw_ring(c, cx, cy, 108, 10, (255, 214, 96, 210))
        draw_circle_filled(c, cx, cy, 34, (255, 232, 142, 180))
    elif stage == 2:
        draw_ring(c, cx, cy, 102, 10, (236, 186, 52, 235))
        draw_circle_filled(c, cx, cy, 68, (206, 58, 44, 175))
        draw_circle_filled(c, cx, cy, 42, (255, 255, 255, 210))
        draw_circle_filled(c, cx, cy, 20, GOLD)
    else:
        draw_ring(c, cx, cy, 118, 8, GOLD_BRIGHT)
        draw_circle_filled(c, cx, cy, 98, (206, 58, 44, 225))
        draw_circle_filled(c, cx, cy, 70, (255, 255, 255, 240))
        draw_circle_filled(c, cx, cy, 44, (206, 58, 44, 240))
        draw_circle_filled(c, cx, cy, 22, GOLD)
    c.save_png(path)


def make_target_break(path: pathlib.Path, stage: int) -> None:
    """256x256 target break animation frames (1=crack/flash, 2=splitting shards, 3=burst dust)."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    cx, cy = 128, 128
    if stage == 1:
        draw_circle_filled(c, cx, cy, 106, GOLD_BRIGHT)
        draw_circle_filled(c, cx, cy, 92, CRIMSON)
        draw_circle_filled(c, cx, cy, 62, WHITE)
        draw_circle_filled(c, cx, cy, 32, GOLD)
        # Bold jagged crack lines
        draw_thick_line(c, 52, 48, 128, 128, INK, thickness=12)
        draw_thick_line(c, 128, 128, 212, 198, INK, thickness=12)
        draw_thick_line(c, 196, 54, 128, 128, INK, thickness=10)
        draw_thick_line(c, 128, 128, 66, 206, INK, thickness=10)
    elif stage == 2:
        # Four flying broken quarters
        for ox, oy in ((-46, -42), (48, -38), (-44, 46), (46, 44)):
            c.fill_rect(cx + ox - 34, cy + oy - 30, cx + ox + 34, cy + oy + 30, CRIMSON)
            c.stroke_rect(cx + ox - 34, cy + oy - 30, cx + ox + 34, cy + oy + 30, INK, thickness=6)
            c.fill_rect(cx + ox - 16, cy + oy - 14, cx + ox + 16, cy + oy + 14, WHITE)
        draw_ring(c, cx, cy, 86, 10, GOLD_BRIGHT)
    else:
        # Dispersing splinters & impact ring
        draw_ring(c, cx, cy, 114, 8, (255, 224, 118, 175))
        for ox, oy in ((-76, -68), (78, -64), (-80, 68), (74, 72), (0, -86), (0, 86)):
            c.fill_rect(cx + ox - 16, cy + oy - 12, cx + ox + 16, cy + oy + 12, (206, 58, 44, 180))
            c.stroke_rect(cx + ox - 16, cy + oy - 12, cx + ox + 16, cy + oy + 12, (30, 32, 40, 180), thickness=4)
    c.save_png(path)


def make_stun_stars(path: pathlib.Path) -> None:
    """256x128 spinning dizzy stun stars halo."""
    c = Canvas(256, 128, (0, 0, 0, 0))
    # Elliptical dizzy orbit ring
    for i in range(48):
        a0 = (i / 48.0) * math.tau
        a1 = ((i + 1) / 48.0) * math.tau
        x0 = int(128 + math.cos(a0) * 96)
        y0 = int(64 + math.sin(a0) * 32)
        x1 = int(128 + math.cos(a1) * 96)
        y1 = int(64 + math.sin(a1) * 32)
        draw_thick_line(c, x0, y0, x1, y1, (255, 226, 98, 210), thickness=5)
    # Three bright star bursts on the orbit
    for sx, sy in ((46, 58), (128, 30), (210, 66)):
        draw_thick_line(c, sx - 18, sy, sx + 18, sy, INK, thickness=12)
        draw_thick_line(c, sx, sy - 18, sx, sy + 18, INK, thickness=12)
        draw_thick_line(c, sx - 14, sy, sx + 14, sy, GOLD_BRIGHT, thickness=7)
        draw_thick_line(c, sx, sy - 14, sx, sy + 14, GOLD_BRIGHT, thickness=7)
    c.save_png(path)


def make_title_card(path: pathlib.Path) -> None:
    """800x600 placeholder title card for Stage 6 Pod Target Arena."""
    c = Canvas(800, 600, (242, 234, 218, 255))
    draw_placeholder_box(
        c,
        20,
        20,
        780,
        580,
        fill=(242, 218, 186, 255),
        border=INK,
        accent=CRIMSON,
        lines=[
            ("PLACEHOLDER", 5),
            ("LION TARGET ARENA", 4),
            ("TITLE CARD (800X600)", 3),
        ],
        border_thickness=10,
    )
    c.save_png(path)


def make_menu_icon(path: pathlib.Path) -> None:
    """400x300 placeholder menu icon for Stage 6 Pod Target Arena."""
    c = Canvas(400, 300, (242, 234, 218, 255))
    draw_placeholder_box(
        c,
        12,
        12,
        388,
        288,
        fill=(242, 218, 186, 255),
        border=INK,
        accent=CRIMSON,
        lines=[
            ("PLACEHOLDER", 3),
            ("TARGET ARENA", 3),
            ("MENU ICON", 3),
        ],
        border_thickness=8,
    )
    c.save_png(path)


def generate_all(art_dir: pathlib.Path, force: bool = False) -> list[pathlib.Path]:
    targets = [
        (art_dir / "background" / "pod_arena_bg.png", make_arena_bg),
        (art_dir / "objects" / "pod_lion_vehicle.png", make_lion_vehicle),
        (art_dir / "objects" / "pod_lion_stunned.png", make_lion_stunned),
        (art_dir / "objects" / "pod_platform.png", make_platform),
        (art_dir / "objects" / "pod_ground.png", make_ground),
        (art_dir / "objects" / "pod_sword_idle.png", make_sword_idle),
        (art_dir / "objects" / "pod_sword_shoot_01.png", lambda p: make_sword_shoot(p, 1)),
        (art_dir / "objects" / "pod_sword_shoot_02.png", lambda p: make_sword_shoot(p, 2)),
        (art_dir / "objects" / "pod_sword_qi_01.png", lambda p: make_sword_qi_frame(p, 1)),
        (art_dir / "objects" / "pod_sword_qi_02.png", lambda p: make_sword_qi_frame(p, 2)),
        (art_dir / "objects" / "pod_sword_qi_03.png", lambda p: make_sword_qi_frame(p, 3)),
        (art_dir / "objects" / "pod_target_form_01.png", lambda p: make_target_form(p, 1)),
        (art_dir / "objects" / "pod_target_form_02.png", lambda p: make_target_form(p, 2)),
        (art_dir / "objects" / "pod_target_form_03.png", lambda p: make_target_form(p, 3)),
        (art_dir / "objects" / "pod_target_idle.png", make_target_idle),
        (art_dir / "objects" / "pod_target_break_01.png", lambda p: make_target_break(p, 1)),
        (art_dir / "objects" / "pod_target_break_02.png", lambda p: make_target_break(p, 2)),
        (art_dir / "objects" / "pod_target_break_03.png", lambda p: make_target_break(p, 3)),
        (art_dir / "objects" / "pod_stun_stars.png", make_stun_stars),
        (art_dir / "ui" / "pod_target_arena_title_card.png", make_title_card),
        (art_dir / "ui" / "pod_target_arena_icon.png", make_menu_icon),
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
        description="Generate G11 Pod Platformer & Target Arena placeholder PNGs under game/art/."
    )
    parser.add_argument("--force", action="store_true", help="Overwrite existing art PNGs.")
    args = parser.parse_args()

    art_dir = TOOLS_DIR.parent / "art"
    written = generate_all(art_dir, force=args.force)
    for p in written:
        print(f"Wrote {p.relative_to(TOOLS_DIR.parent.parent)}")
    if not written:
        print("All Pod Platformer G11 placeholder PNGs already exist (pass --force to overwrite).")


if __name__ == "__main__":
    main()
