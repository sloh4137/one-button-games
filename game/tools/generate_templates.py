#!/usr/bin/env python3
"""Generate Procreate art templates and G1 placeholder sprites (stdlib only).

Run from the repo root or game/ directory:
    python3 game/tools/generate_templates.py

Templates are written to game/art/templates/ — import a template PNG into
Procreate as a locked bottom layer, draw above it, and hide the template layer
before exporting PNGs with transparent background.

Placeholders are only written when --placeholders is passed (or if missing),
so re-running template generation never clobbers your hand-drawn Procreate art.
"""

from __future__ import annotations

import argparse
import math
import pathlib
import struct
import zlib

# Compact 5x7 uppercase bitmap font for clean guide labels on templates.
FONT_5X7: dict[str, tuple[str, ...]] = {
    "A": ("01110", "10001", "10001", "11111", "10001", "10001", "10001"),
    "B": ("11110", "10001", "10001", "11110", "10001", "10001", "11110"),
    "C": ("01110", "10001", "10000", "10000", "10000", "10001", "01110"),
    "D": ("11100", "10010", "10001", "10001", "10001", "10010", "11100"),
    "E": ("11111", "10000", "10000", "11110", "10000", "10000", "11111"),
    "F": ("11111", "10000", "10000", "11110", "10000", "10000", "10000"),
    "G": ("01110", "10001", "10000", "10111", "10001", "10001", "01110"),
    "H": ("10001", "10001", "10001", "11111", "10001", "10001", "10001"),
    "I": ("01110", "00100", "00100", "00100", "00100", "00100", "01110"),
    "J": ("00111", "00010", "00010", "00010", "10010", "10010", "01100"),
    "K": ("10001", "10010", "10100", "11000", "10100", "10010", "10001"),
    "L": ("10000", "10000", "10000", "10000", "10000", "10000", "11111"),
    "M": ("10001", "11011", "10101", "10101", "10001", "10001", "10001"),
    "N": ("10001", "11001", "10101", "10011", "10001", "10001", "10001"),
    "O": ("01110", "10001", "10001", "10001", "10001", "10001", "01110"),
    "P": ("11110", "10001", "10001", "11110", "10000", "10000", "10000"),
    "Q": ("01110", "10001", "10001", "10001", "10101", "10010", "01101"),
    "R": ("11110", "10001", "10001", "11110", "10100", "10010", "10001"),
    "S": ("01111", "10000", "10000", "01110", "00001", "00001", "11110"),
    "T": ("11111", "00100", "00100", "00100", "00100", "00100", "00100"),
    "U": ("10001", "10001", "10001", "10001", "10001", "10001", "01110"),
    "V": ("10001", "10001", "10001", "10001", "10001", "01010", "00100"),
    "W": ("10001", "10001", "10001", "10101", "10101", "11011", "10001"),
    "X": ("10001", "10001", "01010", "00100", "01010", "10001", "10001"),
    "Y": ("10001", "10001", "01010", "00100", "00100", "00100", "00100"),
    "Z": ("11111", "00001", "00010", "00100", "01000", "10000", "11111"),
    "0": ("01110", "10011", "10101", "10101", "11001", "10001", "01110"),
    "1": ("00100", "01100", "00100", "00100", "00100", "00100", "01110"),
    "2": ("01110", "10001", "00001", "00110", "01000", "10000", "11111"),
    "3": ("11110", "00001", "00001", "01110", "00001", "00001", "11110"),
    "4": ("00010", "00110", "01010", "10010", "11111", "00010", "00010"),
    "5": ("11111", "10000", "11110", "00001", "00001", "10001", "01110"),
    "6": ("01110", "10000", "11110", "10001", "10001", "10001", "01110"),
    "7": ("11111", "00001", "00010", "00100", "01000", "01000", "01000"),
    "8": ("01110", "10001", "10001", "01110", "10001", "10001", "01110"),
    "9": ("01110", "10001", "10001", "01111", "00001", "00001", "01110"),
    " ": ("00000", "00000", "00000", "00000", "00000", "00000", "00000"),
    "-": ("00000", "00000", "00000", "11111", "00000", "00000", "00000"),
    "=": ("00000", "00000", "11111", "00000", "11111", "00000", "00000"),
    "(": ("00010", "00100", "01000", "01000", "01000", "00100", "00010"),
    ")": ("01000", "00100", "00010", "00010", "00010", "00100", "01000"),
    ",": ("00000", "00000", "00000", "00000", "00100", "00100", "01000"),
    ".": ("00000", "00000", "00000", "00000", "00000", "01100", "01100"),
    ":": ("00000", "00100", "00100", "00000", "00100", "00100", "00000"),
    "/": ("00001", "00010", "00010", "00100", "01000", "01000", "10000"),
    "%": ("11001", "11010", "00010", "00100", "01000", "01011", "10011"),
    "+": ("00000", "00100", "00100", "11111", "00100", "00100", "00000"),
    "#": ("01010", "01010", "11111", "01010", "11111", "01010", "01010"),
}

RGBA = tuple[int, int, int, int]


class Canvas:
    """Simple RGBA pixel buffer with fast slicing and PNG export."""

    def __init__(self, width: int, height: int, bg: RGBA = (0, 0, 0, 0)) -> None:
        self.width = width
        self.height = height
        self.data = bytearray(bytes(bg) * (width * height))

    def blend_pixel(self, x: int, y: int, color: RGBA) -> None:
        if x < 0 or y < 0 or x >= self.width or y >= self.height:
            return
        sr, sg, sb, sa = color
        if sa == 0:
            return
        idx = (y * self.width + x) * 4
        if sa == 255:
            self.data[idx] = sr
            self.data[idx + 1] = sg
            self.data[idx + 2] = sb
            self.data[idx + 3] = 255
            return
        dr = self.data[idx]
        dg = self.data[idx + 1]
        db = self.data[idx + 2]
        da = self.data[idx + 3]
        inv_sa = 255 - sa
        out_a = sa + (da * inv_sa) // 255
        if out_a == 0:
            return
        self.data[idx] = (sr * sa + dr * da * inv_sa // 255) // out_a
        self.data[idx + 1] = (sg * sa + dg * da * inv_sa // 255) // out_a
        self.data[idx + 2] = (sb * sa + db * da * inv_sa // 255) // out_a
        self.data[idx + 3] = out_a

    def fill_rect(self, x0: int, y0: int, x1: int, y1: int, color: RGBA) -> None:
        x0 = max(0, x0)
        y0 = max(0, y0)
        x1 = min(self.width, x1)
        y1 = min(self.height, y1)
        if x0 >= x1 or y0 >= y1:
            return
        if color[3] == 255:
            row = bytes(color) * (x1 - x0)
            stride = self.width * 4
            for y in range(y0, y1):
                start = y * stride + x0 * 4
                self.data[start : start + len(row)] = row
        else:
            for y in range(y0, y1):
                for x in range(x0, x1):
                    self.blend_pixel(x, y, color)

    def hline(self, x0: int, x1: int, y: int, color: RGBA, thickness: int = 1, dash: int = 0) -> None:
        half = thickness // 2
        if dash <= 0:
            self.fill_rect(x0, y - half, x1, y - half + thickness, color)
            return
        x = x0
        while x < x1:
            seg_end = min(x1, x + dash)
            self.fill_rect(x, y - half, seg_end, y - half + thickness, color)
            x += dash * 2

    def vline(self, x: int, y0: int, y1: int, color: RGBA, thickness: int = 1, dash: int = 0) -> None:
        half = thickness // 2
        if dash <= 0:
            self.fill_rect(x - half, y0, x - half + thickness, y1, color)
            return
        y = y0
        while y < y1:
            seg_end = min(y1, y + dash)
            self.fill_rect(x - half, y, x - half + thickness, seg_end, color)
            y += dash * 2

    def stroke_rect(
        self, x0: int, y0: int, x1: int, y1: int, color: RGBA, thickness: int = 2, dash: int = 0
    ) -> None:
        self.hline(x0, x1, y0, color, thickness, dash)
        self.hline(x0, x1, y1, color, thickness, dash)
        self.vline(x0, y0, y1, color, thickness, dash)
        self.vline(x1, y0, y1, color, thickness, dash)

    def fill_ellipse(self, cx: float, cy: float, rx: float, ry: float, color: RGBA) -> None:
        x0 = max(0, int(math.floor(cx - rx - 1)))
        x1 = min(self.width - 1, int(math.ceil(cx + rx + 1)))
        y0 = max(0, int(math.floor(cy - ry - 1)))
        y1 = min(self.height - 1, int(math.ceil(cy + ry + 1)))
        inv_rx2 = 1.0 / (rx * rx)
        inv_ry2 = 1.0 / (ry * ry)
        for y in range(y0, y1 + 1):
            dy2 = (y - cy) * (y - cy) * inv_ry2
            if dy2 > 1.0:
                continue
            for x in range(x0, x1 + 1):
                dx = x - cx
                if dx * dx * inv_rx2 + dy2 <= 1.0:
                    self.blend_pixel(x, y, color)

    def stroke_ellipse(
        self, cx: float, cy: float, rx: float, ry: float, thickness: float, color: RGBA
    ) -> None:
        outer_rx = rx + thickness * 0.5
        outer_ry = ry + thickness * 0.5
        inner_rx = max(0.5, rx - thickness * 0.5)
        inner_ry = max(0.5, ry - thickness * 0.5)
        x0 = max(0, int(math.floor(cx - outer_rx - 1)))
        x1 = min(self.width - 1, int(math.ceil(cx + outer_rx + 1)))
        y0 = max(0, int(math.floor(cy - outer_ry - 1)))
        y1 = min(self.height - 1, int(math.ceil(cy + outer_ry + 1)))
        inv_orx2 = 1.0 / (outer_rx * outer_rx)
        inv_ory2 = 1.0 / (outer_ry * outer_ry)
        inv_irx2 = 1.0 / (inner_rx * inner_rx)
        inv_iry2 = 1.0 / (inner_ry * inner_ry)
        for y in range(y0, y1 + 1):
            dy = y - cy
            dy2_o = dy * dy * inv_ory2
            if dy2_o > 1.0:
                continue
            dy2_i = dy * dy * inv_iry2
            for x in range(x0, x1 + 1):
                dx = x - cx
                if dx * dx * inv_orx2 + dy2_o <= 1.0 and dx * dx * inv_irx2 + dy2_i >= 1.0:
                    self.blend_pixel(x, y, color)

    def draw_capsule(
        self, x0: float, y0: float, x1: float, y1: float, radius: float, color: RGBA
    ) -> None:
        """Draw a thick rounded line segment."""
        min_x = max(0, int(math.floor(min(x0, x1) - radius - 1)))
        max_x = min(self.width - 1, int(math.ceil(max(x0, x1) + radius + 1)))
        min_y = max(0, int(math.floor(min(y0, y1) - radius - 1)))
        max_y = min(self.height - 1, int(math.ceil(max(y0, y1) + radius + 1)))
        vx = x1 - x0
        vy = y1 - y0
        len2 = vx * vx + vy * vy
        r2 = radius * radius
        for y in range(min_y, max_y + 1):
            for x in range(min_x, max_x + 1):
                if len2 == 0.0:
                    t = 0.0
                else:
                    t = max(0.0, min(1.0, ((x - x0) * vx + (y - y0) * vy) / len2))
                px = x0 + t * vx
                py = y0 + t * vy
                dx = x - px
                dy = y - py
                if dx * dx + dy * dy <= r2:
                    self.blend_pixel(x, y, color)

    def draw_arc(
        self,
        cx: float,
        cy: float,
        rx: float,
        ry: float,
        start_deg: float,
        end_deg: float,
        radius: float,
        color: RGBA,
        steps: int = 36,
    ) -> None:
        prev_x: float | None = None
        prev_y: float | None = None
        for i in range(steps + 1):
            ang = math.radians(start_deg + (end_deg - start_deg) * (i / steps))
            x = cx + math.cos(ang) * rx
            y = cy + math.sin(ang) * ry
            if prev_x is not None and prev_y is not None:
                self.draw_capsule(prev_x, prev_y, x, y, radius, color)
            prev_x, prev_y = x, y

    def draw_text(self, x: int, y: int, text: str, color: RGBA, scale: int = 2) -> None:
        cursor_x = x
        for ch in text.upper():
            glyph = FONT_5X7.get(ch, FONT_5X7[" "])
            for row_i, row in enumerate(glyph):
                for col_i, bit in enumerate(row):
                    if bit == "1":
                        self.fill_rect(
                            cursor_x + col_i * scale,
                            y + row_i * scale,
                            cursor_x + (col_i + 1) * scale,
                            y + (row_i + 1) * scale,
                            color,
                        )
            cursor_x += 6 * scale

    def draw_label_pill(
        self, x: int, y: int, text: str, text_color: RGBA, bg_color: RGBA, scale: int = 2
    ) -> None:
        pad = 3 * scale
        w = len(text) * 6 * scale - scale + pad * 2
        h = 7 * scale + pad * 2
        self.fill_rect(x, y, x + w, y + h, bg_color)
        self.draw_text(x + pad, y + pad, text, text_color, scale)

    def draw_grid(self, spacing: int, color: RGBA) -> None:
        for x in range(spacing, self.width, spacing):
            self.vline(x, 0, self.height, color, thickness=1)
        for y in range(spacing, self.height, spacing):
            self.hline(0, self.width, y, color, thickness=1)

    def draw_blob_silhouette(
        self, foot_cx: float, foot_y: float, height: float, color: RGBA
    ) -> None:
        """Draw a translucent character silhouette scaled so its feet touch foot_y."""
        # Reference proportions match the 512x512 character template:
        # body height = 320px (top y=144, feet y=464), width ~240px.
        s = height / 320.0
        # Rounded torso/head
        self.fill_ellipse(foot_cx, foot_y - 172 * s, 118 * s, 148 * s, color)
        # Stubby feet resting cleanly on foot_y
        self.fill_ellipse(foot_cx - 48 * s, foot_y - 26 * s, 36 * s, 26 * s, color)
        self.fill_ellipse(foot_cx + 48 * s, foot_y - 26 * s, 36 * s, 26 * s, color)

    def save_png(self, path: pathlib.Path) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        stride = self.width * 4
        raw = bytearray()
        for y in range(self.height):
            raw.append(0)  # filter type 0 (None)
            start = y * stride
            raw.extend(self.data[start : start + stride])
        compressed = zlib.compress(bytes(raw), level=6)

        def chunk(tag: bytes, payload: bytes) -> bytes:
            crc = zlib.crc32(tag + payload) & 0xFFFFFFFF
            return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", crc)

        ihdr = struct.pack(">IIBBBBB", self.width, self.height, 8, 6, 0, 0, 0)
        png = (
            b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", compressed)
            + chunk(b"IEND", b"")
        )
        path.write_bytes(png)


# Palette for Procreate guide templates (light neutral paper + high-contrast guides)
PAPER_BG: RGBA = (245, 243, 238, 255)
GRID_LINE: RGBA = (224, 220, 212, 255)
SAFE_BLUE: RGBA = (46, 134, 222, 255)
CENTER_CYAN: RGBA = (0, 168, 181, 255)
GROUND_RED: RGBA = (220, 62, 62, 255)
HAT_MAGENTA: RGBA = (186, 52, 198, 255)
GRAB_ORANGE: RGBA = (224, 114, 34, 255)
FLAIL_GREEN: RGBA = (54, 152, 86, 255)
SILHOUETTE: RGBA = (120, 130, 148, 85)
LABEL_BG: RGBA = (255, 255, 255, 225)
DARK_TEXT: RGBA = (40, 44, 52, 255)


def make_character_template(out_dir: pathlib.Path) -> None:
    c = Canvas(512, 512, PAPER_BG)
    c.draw_grid(32, GRID_LINE)
    c.stroke_rect(48, 48, 464, 480, SAFE_BLUE, thickness=2, dash=10)
    c.draw_blob_silhouette(256, 464, 320, SILHOUETTE)

    # Center line and ground line
    c.vline(256, 0, 512, CENTER_CYAN, thickness=2, dash=8)
    c.hline(0, 512, 464, GROUND_RED, thickness=3)

    # Hat attachment crosshair at (256, 144)
    c.stroke_ellipse(256, 144, 14, 14, 3, HAT_MAGENTA)
    c.hline(234, 278, 144, HAT_MAGENTA, thickness=2)
    c.vline(256, 122, 166, HAT_MAGENTA, thickness=2)

    # Labels
    c.draw_label_pill(12, 10, "CHARACTER 512X512 (HIDE LAYER BEFORE EXPORT)", DARK_TEXT, LABEL_BG, 1)
    c.draw_label_pill(56, 56, "SAFE AREA", SAFE_BLUE, LABEL_BG, 1)
    c.draw_label_pill(276, 134, "HAT POINT (256,144)", HAT_MAGENTA, LABEL_BG, 1)
    c.draw_label_pill(14, 438, "GROUND LINE Y=464", GROUND_RED, LABEL_BG, 1)
    c.draw_label_pill(264, 486, "CENTER X=256", CENTER_CYAN, LABEL_BG, 1)
    c.save_png(out_dir / "template_character_512.png")


def make_character_flail_template(out_dir: pathlib.Path) -> None:
    """512x512 template for the picked-up / dangling / flailing animation.

    Generates both a PNG guide (for Procreate / raster apps) and a layered SVG
    guide (for Affinity / vector apps) aligned to the exact blob proportions
    and Character.tscn HatAnchor (256, 144).
    """
    c = Canvas(512, 512, PAPER_BG)
    c.draw_grid(32, GRID_LINE)

    # Safe area for wide kicking limbs so nothing clips at canvas edges
    c.stroke_rect(48, 48, 464, 480, SAFE_BLUE, thickness=2, dash=10)

    # Subtle leg-flail zone band (dangling legs kick freely in mid-air)
    c.fill_rect(72, 296, 440, 468, (54, 152, 86, 26))
    c.stroke_rect(72, 296, 440, 468, FLAIL_GREEN, thickness=2, dash=8)

    # Reference silhouette matching blob_idle_01 body (y=147..298, x=127..394)
    c.fill_ellipse(256, 222, 130, 74, SILHOUETTE)
    # Ghost dangling/kicking leg hints swinging outward from hip sockets
    c.draw_capsule(212, 292, 146, 396, 16, SILHOUETTE)
    c.draw_capsule(146, 396, 118, 432, 14, SILHOUETTE)
    c.draw_capsule(300, 292, 366, 396, 16, SILHOUETTE)
    c.draw_capsule(366, 396, 394, 432, 14, SILHOUETTE)

    # Pendulum swing arcs pivoting from the cursor grab point (256, 144)
    c.draw_arc(256, 144, 156, 156, 62, 118, 1.5, GRAB_ORANGE, steps=32)
    c.draw_arc(256, 144, 305, 305, 58, 122, 1.5, FLAIL_GREEN, steps=44)

    # Center plumb line & subtle reference line where idle ground used to be
    c.vline(256, 0, 512, CENTER_CYAN, thickness=2, dash=8)
    c.hline(48, 464, 464, (220, 62, 62, 110), thickness=2, dash=8)

    # Cursor pinch / grab point + HatAnchor crosshair at (256, 144)
    c.stroke_ellipse(256, 144, 18, 18, 3, GRAB_ORANGE)
    c.stroke_ellipse(256, 144, 10, 10, 2, HAT_MAGENTA)
    c.hline(228, 284, 144, GRAB_ORANGE, thickness=2)
    c.vline(256, 110, 174, GRAB_ORANGE, thickness=2)
    # Little cursor pointer icon pointing right at (256, 144) from above
    c.draw_capsule(256, 86, 256, 126, 3.0, GRAB_ORANGE)
    c.draw_capsule(242, 112, 256, 126, 3.0, GRAB_ORANGE)
    c.draw_capsule(270, 112, 256, 126, 3.0, GRAB_ORANGE)

    # Labels
    c.draw_label_pill(12, 10, "FLAIL / PICKUP 512X512 (HIDE GUIDE BEFORE EXPORT)", DARK_TEXT, LABEL_BG, 1)
    c.draw_label_pill(56, 56, "SAFE AREA (KEEP KICKS INSIDE)", SAFE_BLUE, LABEL_BG, 1)
    c.draw_label_pill(282, 122, "CURSOR GRAB + HAT", GRAB_ORANGE, LABEL_BG, 1)
    c.draw_label_pill(282, 140, "PIVOT (256,144)", HAT_MAGENTA, LABEL_BG, 1)
    c.draw_label_pill(184, 214, "BODY DANGLE SWING", DARK_TEXT, LABEL_BG, 1)
    c.draw_label_pill(80, 304, "LEG FLAIL ZONE (NO GROUND)", FLAIL_GREEN, LABEL_BG, 1)
    c.draw_label_pill(80, 444, "IDLE GROUND REF Y=464", GROUND_RED, LABEL_BG, 1)
    c.draw_label_pill(12, 488, "FILL #EBEBEB  STROKE 8.5PX  4-8 FRAMES AT 12FPS", DARK_TEXT, LABEL_BG, 1)
    c.save_png(out_dir / "template_character_flail_512.png")

    svg = """<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<svg width="512" height="512" viewBox="0 0 512 512" version="1.1" xmlns="http://www.w3.org/2000/svg">
  <!--
    Picked-Up / Flailing Animation Template (512x512)
    Export each frame (with the Guides group hidden!) to:
      game/art/characters/blob/flail_animation/blob_flail_01.svg
      game/art/characters/blob/flail_animation/blob_flail_02.svg  (etc., 4-8 frames)
    Then run game/tools/build_animations.gd (Ctrl+Shift+X in Godot).
    Fill with light gray (#ebebeb) and ~8.5px black strokes so player color tinting works cleanly.
  -->
  <g id="Guides" opacity="0.95">
    <!-- Background paper (hide entire Guides group before export) -->
    <rect x="0" y="0" width="512" height="512" fill="#f5f3ee"/>

    <!-- 32px grid -->
    <g stroke="#e0dcd4" stroke-width="1">
      <path d="M32,0 V512 M64,0 V512 M96,0 V512 M128,0 V512 M160,0 V512 M192,0 V512 M224,0 V512 M256,0 V512 M288,0 V512 M320,0 V512 M352,0 V512 M384,0 V512 M416,0 V512 M448,0 V512 M480,0 V512"/>
      <path d="M0,32 H512 M0,64 H512 M0,96 H512 M0,128 H512 M0,160 H512 M0,192 H512 M0,224 H512 M0,256 H512 M0,288 H512 M0,320 H512 M0,352 H512 M0,384 H512 M0,416 H512 M0,448 H512 M0,480 H512"/>
    </g>

    <!-- Safe area -->
    <rect x="48" y="48" width="416" height="432" fill="none" stroke="#2e86de" stroke-width="2" stroke-dasharray="10,8"/>

    <!-- Leg flail zone -->
    <rect x="72" y="296" width="368" height="172" rx="16" fill="#369856" fill-opacity="0.10" stroke="#369856" stroke-width="2" stroke-dasharray="8,6"/>

    <!-- Center plumb line & idle ground reference -->
    <line x1="256" y1="0" x2="256" y2="512" stroke="#00a8b5" stroke-width="2" stroke-dasharray="8,6"/>
    <line x1="48" y1="464" x2="464" y2="464" stroke="#dc3e3e" stroke-opacity="0.45" stroke-width="2" stroke-dasharray="8,6"/>

    <!-- Reference ghost of idle blob body + swinging pose hints -->
    <g id="BlobReference" opacity="0.28">
      <!-- Center torso (matches blob_idle_01 bounds: x=127..394, y=147..298) -->
      <rect x="128" y="147" width="256" height="151" rx="68" fill="#788294" stroke="#444c5a" stroke-width="3"/>
      <!-- Eye position hints -->
      <circle cx="212" cy="188" r="7" fill="#282c34"/>
      <circle cx="288" cy="187" r="7" fill="#282c34"/>
      <!-- Kicking leg pose hints (splayed out in mid-air) -->
      <path d="M210,292 Q180,355 130,412" fill="none" stroke="#788294" stroke-width="28" stroke-linecap="round"/>
      <path d="M302,292 Q332,355 382,412" fill="none" stroke="#788294" stroke-width="28" stroke-linecap="round"/>
    </g>

    <!-- Pendulum swing arcs pivoting around cursor grab point (256, 144) -->
    <path d="M180,280 A156,156 0 0,0 332,280" fill="none" stroke="#e07222" stroke-width="2.5" stroke-dasharray="6,5"/>
    <path d="M98,405 A305,305 0 0,0 414,405" fill="none" stroke="#369856" stroke-width="2.5" stroke-dasharray="6,5"/>

    <!-- Cursor grab / pinch point & HatAnchor at (256, 144) -->
    <g id="GrabAndHatAnchor">
      <line x1="256" y1="84" x2="256" y2="124" stroke="#e07222" stroke-width="4" stroke-linecap="round"/>
      <path d="M242,110 L256,125 L270,110" fill="none" stroke="#e07222" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/>
      <circle cx="256" cy="144" r="18" fill="none" stroke="#e07222" stroke-width="3"/>
      <circle cx="256" cy="144" r="9" fill="none" stroke="#ba34c6" stroke-width="2.5"/>
      <line x1="230" y1="144" x2="282" y2="144" stroke="#e07222" stroke-width="2"/>
      <line x1="256" y1="118" x2="256" y2="170" stroke="#e07222" stroke-width="2"/>
    </g>

    <!-- Labels -->
    <g font-family="sans-serif" font-size="13" font-weight="bold">
      <rect x="10" y="8" width="415" height="22" rx="4" fill="#ffffff" fill-opacity="0.9"/>
      <text x="18" y="23" fill="#282c34">FLAIL / PICKUP 512x512 — HIDE "Guides" GROUP BEFORE EXPORT</text>

      <rect x="56" y="54" width="188" height="20" rx="4" fill="#ffffff" fill-opacity="0.9"/>
      <text x="62" y="68" fill="#2e86de">SAFE AREA (48..464)</text>

      <rect x="282" y="122" width="176" height="36" rx="4" fill="#ffffff" fill-opacity="0.9"/>
      <text x="288" y="137" fill="#e07222">CURSOR GRAB + HAT</text>
      <text x="288" y="152" fill="#ba34c6">PIVOT (256, 144)</text>

      <rect x="80" y="302" width="218" height="20" rx="4" fill="#ffffff" fill-opacity="0.9"/>
      <text x="86" y="316" fill="#369856">LEG FLAIL ZONE (MID-AIR)</text>

      <rect x="80" y="440" width="166" height="20" rx="4" fill="#ffffff" fill-opacity="0.9"/>
      <text x="86" y="454" fill="#dc3e3e">IDLE GROUND REF Y=464</text>

      <rect x="10" y="484" width="492" height="20" rx="4" fill="#ffffff" fill-opacity="0.9"/>
      <text x="18" y="498" fill="#282c34">Fill: #ebebeb (for tinting) · Stroke: ~8.5px black · Export: flail_animation/blob_flail_01.svg</text>
    </g>
  </g>

  <!-- Draw your animation frames inside this group (duplicate artboard/layer per frame) -->
  <g id="Frame1">
  </g>
</svg>
"""
    (out_dir / "template_character_flail_512.svg").write_text(svg, encoding="utf-8")


def make_hat_template(out_dir: pathlib.Path) -> None:
    c = Canvas(256, 256, PAPER_BG)
    c.draw_grid(32, GRID_LINE)
    c.stroke_rect(24, 24, 232, 232, SAFE_BLUE, thickness=2, dash=8)

    # Ghost of top of character head below y=192 so hats sit naturally
    c.fill_ellipse(128, 340, 118, 148, SILHOUETTE)
    # Suggested hat silhouette guide
    c.fill_rect(64, 90, 192, 192, (186, 52, 198, 45))
    c.fill_rect(42, 174, 214, 194, (186, 52, 198, 65))

    # Center line and head anchor at (128, 192)
    c.vline(128, 0, 256, CENTER_CYAN, thickness=2, dash=6)
    c.hline(0, 256, 192, HAT_MAGENTA, thickness=3)
    c.stroke_ellipse(128, 192, 10, 10, 2, HAT_MAGENTA)

    c.draw_label_pill(8, 6, "HAT 256X256 (NO TINT)", DARK_TEXT, LABEL_BG, 1)
    c.draw_label_pill(30, 30, "SAFE AREA", SAFE_BLUE, LABEL_BG, 1)
    c.draw_label_pill(8, 200, "HEAD ANCHOR (128,192)", HAT_MAGENTA, LABEL_BG, 1)
    c.save_png(out_dir / "template_hat_256.png")


def make_prop_template(out_dir: pathlib.Path, size: int) -> None:
    c = Canvas(size, size, PAPER_BG)
    grid = 32 if size == 256 else 64
    margin = size // 10
    ground_y = size - margin
    c.draw_grid(grid, GRID_LINE)
    c.stroke_rect(margin, margin, size - margin, size - margin // 2, SAFE_BLUE, thickness=2, dash=8)

    # Character silhouette ghost on the left for relative scale
    char_h = 320 * (size / 512.0) if size == 512 else 180.0
    c.draw_blob_silhouette(size * 0.25, ground_y, char_h, SILHOUETTE)

    c.vline(size // 2, 0, size, CENTER_CYAN, thickness=2, dash=8)
    c.hline(0, size, ground_y, GROUND_RED, thickness=3)

    scale = 1 if size == 256 else 2
    c.draw_label_pill(8, 8, f"PROP {size}X{size}", DARK_TEXT, LABEL_BG, scale)
    c.draw_label_pill(margin + 6, margin + 6, "SAFE AREA", SAFE_BLUE, LABEL_BG, 1)
    c.draw_label_pill(8, ground_y - 20, f"GROUND Y={ground_y}", GROUND_RED, LABEL_BG, 1)
    c.save_png(out_dir / f"template_prop_{size}.png")


def make_title_card_template(out_dir: pathlib.Path) -> None:
    c = Canvas(800, 600, PAPER_BG)
    c.draw_grid(50, GRID_LINE)
    c.stroke_rect(48, 48, 752, 552, SAFE_BLUE, thickness=3, dash=12)
    # Suggested title band
    c.fill_rect(64, 64, 736, 180, (46, 134, 222, 35))
    c.draw_blob_silhouette(400, 520, 240, SILHOUETTE)

    c.vline(400, 0, 600, CENTER_CYAN, thickness=2, dash=10)
    c.hline(0, 800, 300, CENTER_CYAN, thickness=2, dash=10)

    c.draw_label_pill(14, 12, "TITLE CARD / MENU ICON 800X600 (DISPLAYED AT 400X300)", DARK_TEXT, LABEL_BG, 2)
    c.draw_label_pill(74, 76, "TITLE TEXT AREA", SAFE_BLUE, LABEL_BG, 2)
    c.draw_label_pill(56, 514, "SAFE AREA (48PX MARGIN)", SAFE_BLUE, LABEL_BG, 2)
    c.save_png(out_dir / "template_title_card_800x600.png")


def make_lane_bg_template(out_dir: pathlib.Path) -> None:
    c = Canvas(1280, 720, PAPER_BG)
    c.draw_grid(64, GRID_LINE)
    c.stroke_rect(32, 32, 1248, 688, SAFE_BLUE, thickness=3, dash=14)

    # Ground strip band (~20% bottom) + horizon guide
    ground_y = 576
    c.fill_rect(0, ground_y, 1280, 720, (220, 62, 62, 28))
    c.hline(0, 1280, ground_y, GROUND_RED, thickness=4)
    c.hline(0, 1280, 360, CENTER_CYAN, thickness=2, dash=12)
    c.vline(640, 0, 720, CENTER_CYAN, thickness=2, dash=12)

    # Scale reference runner standing on ground
    c.draw_blob_silhouette(260, ground_y, 200, SILHOUETTE)

    c.draw_label_pill(16, 14, "SPLIT-SCREEN LANE BG 1280X720 (2X OF 640X360 LANE)", DARK_TEXT, LABEL_BG, 2)
    c.draw_label_pill(20, ground_y - 36, "GROUND LINE Y=576", GROUND_RED, LABEL_BG, 2)
    c.draw_label_pill(180, ground_y - 235, "RUNNER SCALE REF", DARK_TEXT, LABEL_BG, 2)
    c.save_png(out_dir / "template_lane_bg_1280x720.png")


def make_4k_bg_template(out_dir: pathlib.Path) -> None:
    c = Canvas(3840, 2160, PAPER_BG)
    # 192px grid (10x6 cells across 3840x2160 -> matches 96px in 1080p layout units)
    c.draw_grid(192, GRID_LINE)
    # TV overscan safe area (5% margin: 192px X, 108px Y)
    c.stroke_rect(192, 108, 3648, 2052, SAFE_BLUE, thickness=6, dash=28)
    # Center crosshairs
    c.vline(1920, 0, 2160, CENTER_CYAN, thickness=4, dash=24)
    c.hline(0, 3840, 1080, CENTER_CYAN, thickness=4, dash=24)
    # Ground reference band
    ground_y = 1800
    c.hline(0, 3840, ground_y, GROUND_RED, thickness=6)

    # Typical on-screen character scale at 4K: 110 layout units = 220 real 4K pixels
    c.draw_blob_silhouette(640, ground_y, 220, SILHOUETTE)
    # Join-screen larger character scale: 180 layout units = 360 real 4K pixels
    c.draw_blob_silhouette(1100, ground_y, 360, SILHOUETTE)

    c.draw_label_pill(48, 36, "FULL-SCREEN 4K BACKGROUND 3840X2160 (2X OF 1920X1080)", DARK_TEXT, LABEL_BG, 4)
    c.draw_label_pill(216, 132, "TV SAFE AREA (5% MARGIN)", SAFE_BLUE, LABEL_BG, 4)
    c.draw_label_pill(48, ground_y - 68, "EXAMPLE GROUND Y=1800", GROUND_RED, LABEL_BG, 4)
    c.draw_label_pill(500, ground_y - 280, "GAME SCALE", DARK_TEXT, LABEL_BG, 3)
    c.draw_label_pill(950, ground_y - 420, "JOIN SCALE", DARK_TEXT, LABEL_BG, 3)
    c.save_png(out_dir / "template_bg_4k_3840x2160.png")


def _draw_placeholder_blob_body(path: pathlib.Path, squish: float) -> None:
    """Draw a white-filled, thick-outlined placeholder blob for tint testing.

    Feet always stay locked on y=464, centered at x=256.
    Top of head sits at y=144 in frame 1 (squish=0.0).
    """
    c = Canvas(512, 512, (0, 0, 0, 0))
    ink: RGBA = (30, 28, 34, 255)
    fill: RGBA = (255, 255, 255, 255)
    shade: RGBA = (226, 226, 232, 255)  # light gray tints into a darker shade of player color

    rx = 114.0 + squish * 7.0
    ry = 148.0 - squish * 4.0
    cy = 464.0 - 22.0 - ry  # keeps bottom near ground while bobbing subtly under the hat

    # Feet (outline + fill)
    for fx in (256.0 - 48.0 - squish * 4.0, 256.0 + 48.0 + squish * 4.0):
        c.fill_ellipse(fx, 444.0, 36.0, 22.0, ink)
        c.fill_ellipse(fx, 444.0, 26.0, 12.0, shade)

    # Body outline + white fill + subtle bottom shading
    c.fill_ellipse(256.0, cy, rx + 11.0, ry + 11.0, ink)
    c.fill_ellipse(256.0, cy, rx, ry, fill)
    # Soft inner shading near bottom so modulate creates a two-tone look
    c.fill_ellipse(256.0, cy + ry * 0.52, rx * 0.78, ry * 0.34, shade)
    # Re-stroke clean rim around body bottom
    c.stroke_ellipse(256.0, cy, rx + 5.5, ry + 5.5, 11.0, ink)

    c.save_png(path)


def _draw_placeholder_blob_face(path: pathlib.Path, squish: float, blink: bool) -> None:
    """Draw untinted eyes + smile on a transparent 512x512 canvas."""
    c = Canvas(512, 512, (0, 0, 0, 0))
    ink: RGBA = (28, 26, 32, 255)
    eye_white: RGBA = (255, 255, 255, 255)

    y_off = squish * 6.0
    eye_y = 264.0 + y_off

    if blink:
        # Happy curved / squint eyes on frame 2
        c.draw_capsule(198.0, eye_y + 2.0, 228.0, eye_y - 4.0, 6.0, ink)
        c.draw_capsule(284.0, eye_y - 4.0, 314.0, eye_y + 2.0, 6.0, ink)
    else:
        for ex in (214.0, 298.0):
            c.fill_ellipse(ex, eye_y, 20.0, 24.0, ink)
            c.fill_ellipse(ex, eye_y, 13.0, 17.0, eye_white)
            c.fill_ellipse(ex + 3.0, eye_y + 2.0, 7.0, 9.0, ink)
            c.fill_ellipse(ex - 2.0, eye_y - 5.0, 3.5, 3.5, eye_white)

    # Simple cheerful smile
    c.draw_arc(256.0, 304.0 + y_off, 30.0, 22.0, 20.0, 160.0, 6.0, ink)
    c.save_png(path)


def _draw_placeholder_tophat(path: pathlib.Path) -> None:
    """Draw an untinted placeholder top hat anchored at (128, 192)."""
    c = Canvas(256, 256, (0, 0, 0, 0))
    ink: RGBA = (24, 24, 30, 255)
    hat_dark: RGBA = (58, 60, 74, 255)
    hat_light: RGBA = (82, 86, 104, 255)
    ribbon: RGBA = (224, 58, 68, 255)

    # Crown outline + fill
    c.fill_rect(64, 56, 192, 184, ink)
    c.fill_rect(74, 66, 182, 178, hat_dark)
    c.fill_rect(82, 70, 114, 152, hat_light)
    # Red hatband
    c.fill_rect(74, 146, 182, 174, ribbon)
    c.hline(74, 182, 146, ink, thickness=6)
    c.hline(74, 182, 174, ink, thickness=6)

    # Curved brim sitting right on head anchor y=192
    c.fill_ellipse(128.0, 186.0, 96.0, 24.0, ink)
    c.fill_ellipse(128.0, 186.0, 84.0, 14.0, hat_dark)
    c.save_png(path)


def make_placeholders(art_dir: pathlib.Path, force: bool = False) -> list[pathlib.Path]:
    created: list[pathlib.Path] = []
    blob_dir = art_dir / "characters" / "blob"
    hat_dir = art_dir / "hats"
    targets = [
        (blob_dir / "blob_idle_01.png", lambda p: _draw_placeholder_blob_body(p, 0.0)),
        (blob_dir / "blob_idle_02.png", lambda p: _draw_placeholder_blob_body(p, 1.0)),
        (blob_dir / "blob_idle_01_face.png", lambda p: _draw_placeholder_blob_face(p, 0.0, False)),
        (blob_dir / "blob_idle_02_face.png", lambda p: _draw_placeholder_blob_face(p, 1.0, True)),
        (hat_dir / "hat_tophat.png", _draw_placeholder_tophat),
    ]
    for path, fn in targets:
        if force or not path.exists():
            fn(path)
            created.append(path)
    return created


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate Procreate templates and placeholder sprites.")
    parser.add_argument(
        "--placeholders",
        action="store_true",
        help="Overwrite placeholder character/hat PNGs even if they already exist.",
    )
    parser.add_argument(
        "--skip-placeholders",
        action="store_true",
        help="Only generate templates; do not write placeholder sprites.",
    )
    args = parser.parse_args()

    script_dir = pathlib.Path(__file__).resolve().parent
    art_dir = script_dir.parent / "art"
    templates_dir = art_dir / "templates"

    print(f"Writing Procreate templates to {templates_dir}...")
    make_character_template(templates_dir)
    make_character_flail_template(templates_dir)
    make_hat_template(templates_dir)
    make_prop_template(templates_dir, 256)
    make_prop_template(templates_dir, 512)
    make_title_card_template(templates_dir)
    make_lane_bg_template(templates_dir)
    make_4k_bg_template(templates_dir)
    print("  Generated 8 template PNGs (+ flail SVG template).")

    if not args.skip_placeholders:
        written = make_placeholders(art_dir, force=args.placeholders)
        print(f"  Generated {len(written)} placeholder sprite PNG(s).")


if __name__ == "__main__":
    main()
