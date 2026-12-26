#!/usr/bin/env python3
"""Split a multi-layer SVG (e.g. exported from Affinity by Canva) into standalone per-layer SVGs.

Workflow (game-plan.md Section 1):
    1. Put every animation frame or prop variant as its own named layer/group in one
       Affinity by Canva document and export a single SVG with all layers visible.
    2. Run:
           python3 game/tools/split_svg_layers.py <downloaded.svg> --out game/art/<target_folder>
    3. Godot automatically re-imports the generated `.svg` files!

Layer conventions:
    - Name resolution checks `affinity:id`, `serif:id`, `inkscape:label`, then `id`.
    - Layers prefixed with `_` (e.g. `_Guides`, `_template`) are skipped automatically.
    - Layers hidden via `display:none` or `visibility:hidden` are skipped automatically.
    - Layers prefixed with `+` (e.g. `+base`, `+outline`) are merged into every exported SVG
      in their original z-order position (behind higher layers, in front of lower layers).
    - Single Affinity Artboard wrappers (`<rect id="Artboard1" style="fill:none;"/>` +
      `<g affinity:id="Artboard1">`) are unwrapped automatically while preserving transforms,
      clip-paths, `<defs>`, `<style>`, and `viewBox`.
    - Multi-artboard Affinity exports with matching `<rect id="ArtboardName" x="..." y="..."/>`
      automatically crop each exported SVG's `viewBox`/`width`/`height` to that artboard.
"""

from __future__ import annotations

import argparse
import copy
import pathlib
import re
import sys
import xml.etree.ElementTree as ET
from dataclasses import dataclass, field


SVG_NS = "http://www.w3.org/2000/svg"
XLINK_NS = "http://www.w3.org/1999/xlink"
AFFINITY_NS = "https://www.affinity.studio/"
SERIF_NS = "http://www.serif.com/"
INKSCAPE_NS = "http://www.inkscape.org/namespaces/inkscape"
XML_NS = "http://www.w3.org/XML/1998/namespace"

ET.register_namespace("", SVG_NS)
ET.register_namespace("xlink", XLINK_NS)
ET.register_namespace("affinity", AFFINITY_NS)
ET.register_namespace("serif", SERIF_NS)

SHARED_METADATA_TAGS = {
    "defs",
    "style",
    "title",
    "desc",
    "metadata",
    "linearGradient",
    "radialGradient",
    "clipPath",
    "mask",
    "filter",
    "pattern",
    "symbol",
}

DRAWABLE_LAYER_TAGS = {
    "g",
    "path",
    "rect",
    "circle",
    "ellipse",
    "polygon",
    "polyline",
    "line",
    "text",
    "image",
    "use",
    "switch",
}


@dataclass
class SplitResult:
    written: list[pathlib.Path] = field(default_factory=list)
    skipped_layers: list[str] = field(default_factory=list)
    shared_layers: list[str] = field(default_factory=list)
    skipped_existing: list[pathlib.Path] = field(default_factory=list)


def local_tag(tag: str) -> str:
    if "}" in tag:
        return tag.split("}", 1)[1]
    return tag


def get_layer_name(elem: ET.Element) -> str:
    """Returns the human layer name exported by Affinity/Serif/Inkscape or standard SVG id."""
    for attr in (
        f"{{{AFFINITY_NS}}}id",
        f"{{{SERIF_NS}}}id",
        f"{{{INKSCAPE_NS}}}label",
        "id",
    ):
        val = elem.attrib.get(attr, "").strip()
        if val:
            return val
    return ""


def is_hidden(elem: ET.Element) -> bool:
    style = elem.attrib.get("style", "").replace(" ", "").lower()
    if "display:none" in style or "visibility:hidden" in style:
        return True
    if elem.attrib.get("display", "").strip().lower() == "none":
        return True
    if elem.attrib.get("visibility", "").strip().lower() == "hidden":
        return True
    return False


def is_artboard_placeholder_rect(elem: ET.Element) -> bool:
    """Detects Affinity's invisible artboard bounds `<rect id="Artboard1" style="fill:none;"/>`."""
    if local_tag(elem.tag) != "rect":
        return False
    style = elem.attrib.get("style", "").replace(" ", "").lower()
    fill_attr = elem.attrib.get("fill", "").strip().lower()
    has_no_fill = ("fill:none" in style) or (fill_attr == "none")
    has_stroke = ("stroke:" in style and "stroke:none" not in style) or (
        "stroke" in elem.attrib and elem.attrib.get("stroke", "").strip().lower() != "none"
    )
    if not has_no_fill or has_stroke:
        return False
    name = get_layer_name(elem)
    return bool(name) and ("width" in elem.attrib and "height" in elem.attrib)


def sanitize_filename(name: str, preserve_case: bool = False) -> str:
    s = name.strip()
    if not preserve_case:
        s = s.lower()
    # Replace spaces, hyphens, slashes, dots, and unsafe chars with underscores
    s = re.sub(r"[^A-Za-z0-9_]+", "_", s)
    s = re.sub(r"_+", "_", s).strip("_")
    return s or "layer"


def _copy_wrapper_attrs(wrapper: ET.Element) -> dict[str, str]:
    """Extracts geometric/rendering attributes (transform, clip-path, style, opacity) from an artboard wrapper."""
    keep = {}
    for k, v in wrapper.attrib.items():
        lk = local_tag(k)
        if lk in ("transform", "clip-path", "mask", "filter", "opacity", "style"):
            keep[k] = v
    return keep


def _find_artboard_rects(parent: ET.Element) -> dict[str, ET.Element]:
    rects: dict[str, ET.Element] = {}
    for child in parent:
        if is_artboard_placeholder_rect(child):
            name = get_layer_name(child)
            if name:
                rects[name] = child
    return rects


def _unwrap_single_artboard(
    root: ET.Element,
    artboard_rects: dict[str, ET.Element],
) -> tuple[list[ET.Element], dict[str, str]]:
    """Unwraps Affinity's single `<g affinity:id="Artboard1">` container when present.

    Returns (candidate_elements, inherited_wrapper_attrs).
    """
    drawables = [
        ch
        for ch in root
        if local_tag(ch.tag) in DRAWABLE_LAYER_TAGS and not is_artboard_placeholder_rect(ch)
    ]

    if len(drawables) == 1 and local_tag(drawables[0].tag) == "g":
        only_g = drawables[0]
        g_name = get_layer_name(only_g)
        matches_artboard = (g_name in artboard_rects) or (
            g_name.lower().startswith("artboard") and len(list(only_g)) > 0
        )
        # Only unwrap if the artboard actually holds multiple child layers (or named child groups)
        child_drawables = [ch for ch in only_g if local_tag(ch.tag) in DRAWABLE_LAYER_TAGS]
        if matches_artboard and child_drawables:
            return child_drawables, _copy_wrapper_attrs(only_g)

    return drawables, {}


def _format_num(val: float) -> str:
    if abs(val - round(val)) < 1e-6:
        return str(int(round(val)))
    return f"{val:.4f}".rstrip("0").rstrip(".")


def _parse_numeric_length(raw: str) -> float | None:
    s = raw.strip()
    if not s or s.endswith("%"):
        return None
    m = re.match(r"^([+-]?(?:\d+\.?\d*|\.\d+))(?:px)?$", s, flags=re.IGNORECASE)
    if not m:
        return None
    return float(m.group(1))


def parse_viewbox(svg_root: ET.Element) -> tuple[float, float, float, float]:
    """Extracts (min_x, min_y, width, height) from root `viewBox`, falling back to width/height."""
    vb = svg_root.attrib.get("viewBox", "").strip()
    if vb:
        parts = [p for p in re.split(r"[\s,]+", vb) if p]
        if len(parts) == 4:
            try:
                return float(parts[0]), float(parts[1]), float(parts[2]), float(parts[3])
            except ValueError:
                pass
    w = _parse_numeric_length(svg_root.attrib.get("width", "")) or 512.0
    h = _parse_numeric_length(svg_root.attrib.get("height", "")) or 512.0
    return 0.0, 0.0, w, h


def parse_target_size(spec: str) -> tuple[float, float] | None:
    """Parses `--size 512` or `--size 1280x720` into (width, height)."""
    s = spec.strip().lower()
    if not s:
        return None
    if "x" in s:
        parts = s.split("x", 1)
        w, h = float(parts[0]), float(parts[1])
    else:
        w = h = float(s)
    if w <= 0.0 or h <= 0.0:
        raise ValueError(f"Target size must be positive, got '{spec}'")
    return w, h


def _build_output_svg(
    root: ET.Element,
    metadata_nodes: list[ET.Element],
    ordered_items: list[tuple[int, ET.Element]],
    wrapper_attrs: dict[str, str],
    artboard_rect: ET.Element | None = None,
    target_size: tuple[float, float] | None = None,
) -> ET.Element:
    out_svg = ET.Element(root.tag, dict(root.attrib))

    # Determine source box from artboard rect (multi-artboard) or root viewBox/dimensions.
    src_x, src_y, src_w, src_h = parse_viewbox(root)
    if artboard_rect is not None:
        try:
            rx = float(artboard_rect.attrib.get("x", "0"))
            ry = float(artboard_rect.attrib.get("y", "0"))
            rw = float(artboard_rect.attrib.get("width", "0"))
            rh = float(artboard_rect.attrib.get("height", "0"))
            if rw > 0.0 and rh > 0.0:
                src_x, src_y, src_w, src_h = rx, ry, rw, rh
        except ValueError:
            pass

    # Standardize SVG header to explicit numeric pixel dimensions & origin-zero viewBox
    # (converts Affinity's `width="100%" height="100%"` and any non-zero viewBox/artboard origin).
    out_w, out_h = target_size if target_size is not None else (src_w, src_h)
    out_svg.attrib["width"] = _format_num(out_w)
    out_svg.attrib["height"] = _format_num(out_h)
    out_svg.attrib["viewBox"] = f"0 0 {_format_num(out_w)} {_format_num(out_h)}"

    # Build normalizing transform if origin != (0, 0) or target_size rescales the canvas.
    norm_transforms: list[str] = []
    if target_size is not None and (abs(out_w - src_w) > 1e-6 or abs(out_h - src_h) > 1e-6):
        scale = min(out_w / max(1e-6, src_w), out_h / max(1e-6, src_h))
        ox = (out_w - src_w * scale) * 0.5
        oy = (out_h - src_h * scale) * 0.5
        if abs(ox) > 1e-6 or abs(oy) > 1e-6:
            norm_transforms.append(f"translate({_format_num(ox)},{_format_num(oy)})")
        if abs(scale - 1.0) > 1e-6:
            norm_transforms.append(f"scale({_format_num(scale)})")
    if abs(src_x) > 1e-6 or abs(src_y) > 1e-6:
        norm_transforms.append(f"translate({_format_num(-src_x)},{_format_num(-src_y)})")

    for meta in metadata_nodes:
        out_svg.append(copy.deepcopy(meta))

    ordered_sorted = [el for _, el in sorted(ordered_items, key=lambda pair: pair[0])]

    merged_attrs = dict(wrapper_attrs)
    if norm_transforms:
        existing_tf = merged_attrs.get("transform", "").strip()
        prefix_tf = " ".join(norm_transforms)
        merged_attrs["transform"] = f"{prefix_tf} {existing_tf}".strip()

    if merged_attrs:
        wrap_g = ET.SubElement(out_svg, f"{{{SVG_NS}}}g", merged_attrs)
        for el in ordered_sorted:
            wrap_g.append(copy.deepcopy(el))
    else:
        for el in ordered_sorted:
            out_svg.append(copy.deepcopy(el))

    return out_svg


def _serialize_svg(svg_elem: ET.Element) -> str:
    ET.indent(svg_elem, space="  ")
    body = ET.tostring(svg_elem, encoding="unicode")
    return '<?xml version="1.0" encoding="UTF-8" standalone="no"?>\n' + body + "\n"


def split_svg_layers(
    input_path: pathlib.Path,
    output_dir: pathlib.Path,
    *,
    prefix: str = "",
    sequence: str = "",
    size: str = "",
    preserve_case: bool = False,
    unwrap_artboard: bool = True,
    overwrite: bool = True,
    dry_run: bool = False,
) -> SplitResult:
    """Splits `input_path` into standalone per-layer SVGs inside `output_dir`."""
    tree = ET.parse(input_path)
    root = tree.getroot()
    if local_tag(root.tag) != "svg":
        raise ValueError(f"Expected <svg> root element in {input_path}, got <{local_tag(root.tag)}>")

    # Collect shared document definitions/styles (<defs>, <style>, gradients, clipPaths, etc.)
    metadata_nodes = [ch for ch in root if local_tag(ch.tag) in SHARED_METADATA_TAGS]

    artboard_rects = _find_artboard_rects(root)
    if unwrap_artboard:
        candidates, wrapper_attrs = _unwrap_single_artboard(root, artboard_rects)
    else:
        candidates = [
            ch
            for ch in root
            if local_tag(ch.tag) in DRAWABLE_LAYER_TAGS and not is_artboard_placeholder_rect(ch)
        ]
        wrapper_attrs = {}

    result = SplitResult()
    shared_items: list[tuple[int, ET.Element]] = []
    export_items: list[tuple[int, str, ET.Element]] = []

    unnamed_counter = 1
    for z_idx, elem in enumerate(candidates):
        raw_name = get_layer_name(elem)
        display_name = raw_name or f"layer_{unnamed_counter:02d}"
        if not raw_name:
            unnamed_counter += 1

        if is_hidden(elem):
            result.skipped_layers.append(f"{display_name} (hidden)")
            continue
        if raw_name.startswith("_"):
            result.skipped_layers.append(raw_name)
            continue
        if raw_name.startswith("+"):
            shared_items.append((z_idx, elem))
            result.shared_layers.append(raw_name)
            continue

        export_items.append((z_idx, display_name, elem))

    if not dry_run:
        output_dir.mkdir(parents=True, exist_ok=True)

    target_size = parse_target_size(size) if size else None

    used_stems: dict[str, int] = {}
    for seq_idx, (z_idx, raw_name, elem) in enumerate(export_items, start=1):
        if sequence:
            stem = f"{sequence}{seq_idx:02d}"
        else:
            clean = sanitize_filename(raw_name, preserve_case=preserve_case)
            if prefix:
                clean_prefix = prefix if preserve_case else prefix.lower()
                if not clean.startswith(clean_prefix):
                    clean = f"{prefix}{clean}"
            stem = clean

        # Deduplicate colliding filenames safely
        if stem in used_stems:
            used_stems[stem] += 1
            stem = f"{stem}_{used_stems[stem]}"
        else:
            used_stems[stem] = 1

        out_path = output_dir / f"{stem}.svg"
        if out_path.exists() and not overwrite:
            result.skipped_existing.append(out_path)
            continue

        # Multi-artboard crop only applies when we did NOT unwrap a single artboard
        ab_rect = artboard_rects.get(raw_name) if not wrapper_attrs else None
        out_svg = _build_output_svg(
            root,
            metadata_nodes,
            shared_items + [(z_idx, elem)],
            wrapper_attrs,
            artboard_rect=ab_rect,
            target_size=target_size,
        )
        if not dry_run:
            out_path.write_text(_serialize_svg(out_svg), encoding="utf-8")
        result.written.append(out_path)

    return result


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Split a multi-layer Affinity by Canva SVG into standalone per-layer SVG files.",
    )
    parser.add_argument("input_svg", type=pathlib.Path, help="Path to the multi-layer source SVG.")
    parser.add_argument(
        "--out",
        "-o",
        type=pathlib.Path,
        default=None,
        help="Output folder for split SVGs (default: <input_stem>_layers/ beside source SVG).",
    )
    parser.add_argument(
        "--prefix",
        default="",
        help="Optional filename prefix added to each layer name (e.g. 'hat_' or 'blob_sit_').",
    )
    parser.add_argument(
        "--sequence",
        default="",
        help="Ignore layer names and number outputs sequentially: <sequence>01.svg, <sequence>02.svg, ...",
    )
    parser.add_argument(
        "--size",
        default="",
        help="Optional standardized canvas size (e.g. '512', '256', or '1280x720'); scales content cleanly into 0 0 W H.",
    )
    parser.add_argument(
        "--preserve-case",
        action="store_true",
        help="Keep original layer capitalization instead of lowercase snake_case.",
    )
    parser.add_argument(
        "--no-unwrap-artboard",
        action="store_true",
        help="Do not automatically unwrap a single Affinity Artboard wrapper <g>.",
    )
    parser.add_argument(
        "--no-overwrite",
        action="store_true",
        help="Skip writing files that already exist in the output folder.",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print what would be written/skipped without modifying files.",
    )

    args = parser.parse_args(argv)
    input_path: pathlib.Path = args.input_svg
    if not input_path.is_file():
        print(f"Error: Input SVG not found: {input_path}", file=sys.stderr)
        return 1

    output_dir: pathlib.Path = args.out if args.out is not None else input_path.with_name(f"{input_path.stem}_layers")

    res = split_svg_layers(
        input_path,
        output_dir,
        prefix=args.prefix,
        sequence=args.sequence,
        size=args.size,
        preserve_case=args.preserve_case,
        unwrap_artboard=not args.no_unwrap_artboard,
        overwrite=not args.no_overwrite,
        dry_run=args.dry_run,
    )

    verb = "Would write" if args.dry_run else "Wrote"
    for p in res.written:
        print(f"{verb}: {p}")
    if res.shared_layers:
        print(f"Shared (+base) layers merged into every frame: {', '.join(res.shared_layers)}")
    if res.skipped_layers:
        print(f"Skipped layers (_guide/hidden): {', '.join(res.skipped_layers)}")
    if res.skipped_existing:
        print(f"Skipped existing (--no-overwrite): {len(res.skipped_existing)} file(s)")
    if not res.written:
        print("No exportable layers found.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
