class_name SplitScreen
extends Control
## Reusable 1-to-32+ player split-screen container (game-plan Section 5 & 2a).
##
## Strategies:
##   - ROWS: One wide row per player, max 8 rows per column, balanced across
##           columns so rows stay as tall as possible, with pod-mates grouped
##           adjacent in column-major order.
##   - GRID: Cells keep a landscape 16:9-friendly shape and are as large as
##           possible (1x1, 2x1 @ 960x540, 2x2, 3x3, 4x4, 5x4, 6x6).
##
## 4K Sharpness (Section 2a):
##   Each SubViewport is sized in REAL screen pixels (cell_size * window_scale *
##   resolution_scale) and displayed via a full-rect TextureRect, with the lane's
##   Camera2D zoom set to `pixel_height / lane_height` so framing never depends
##   on player count or screen resolution. Set `resolution_scale = 0.5` as the
##   integrated-graphics fallback on 4K TVs.

const FONT_BOLD: Font = preload("res://art/fonts/sour_gummy_bold.tres")

const MAX_ROWS_PER_COLUMN: int = 8
const DEFAULT_ROW_LANE_HEIGHT: float = 270.0
const DEFAULT_GRID_LANE_HEIGHT: float = 360.0

const BG_COLOR: Color = Color(0.11, 0.12, 0.15, 1.0)
const LEFTOVER_BG: Color = Color(0.15, 0.16, 0.20, 1.0)
const LEFTOVER_BORDER: Color = Color(0.30, 0.33, 0.40, 1.0)
const BADGE_BG: Color = Color(0.992, 0.988, 0.976, 0.94)
const INK_DARK: Color = Color(0.14, 0.14, 0.18, 1.0)
const TEXT_LIGHT: Color = Color(0.95, 0.96, 0.98, 1.0)
const TEXT_MUTED: Color = Color(0.68, 0.72, 0.80, 1.0)
const ELIM_OVERLAY_COLOR: Color = Color(0.16, 0.17, 0.20, 0.68)

enum Strategy {
	ROWS,
	GRID,
}


class LayoutSpec extends RefCounted:
	var strategy: Strategy = Strategy.ROWS
	var player_count: int = 0
	var cols: int = 1
	var rows: int = 1
	var total_cells: int = 1
	var leftover_cells: int = 0
	var cell_size: Vector2 = Vector2(1920.0, 1080.0)
	var origin: Vector2 = Vector2.ZERO
	var cell_rects: Array[Rect2] = []


class CellEntry extends RefCounted:
	var pid: int = -1
	var player: Player = null
	var cell_index: int = 0
	var root_panel: PanelContainer = null
	var border_style: StyleBoxFlat = null
	var viewport_holder: Control = null
	var texture_rect: TextureRect = null
	var sub_viewport: SubViewport = null
	var lane_node: Node = null
	var camera: Camera2D = null
	var badge_panel: PanelContainer = null
	var badge_style: StyleBoxFlat = null
	var hat_icon: TextureRect = null
	var num_label: Label = null
	var elim_overlay: ColorRect = null
	var elim_rank_label: Label = null
	var elim_sub_label: Label = null
	var is_eliminated: bool = false


class LeftoverCard extends RefCounted:
	var panel: PanelContainer = null
	var title_label: Label = null
	var body_label: Label = null


signal layout_updated(spec: LayoutSpec)

## Render resolution multiplier for lane SubViewports: 1.0 = full native (4K on
## a 4K TV), 0.5 = half-res performance fallback.
@export_range(0.25, 1.0, 0.25) var resolution_scale: float = 1.0:
	set(value):
		resolution_scale = clampf(value, 0.25, 1.0)
		_refresh_viewport_sizes()

## When true, all cells share one World2D (Section 5b) instead of isolated worlds.
@export var shared_world: bool = false

## Optional custom authored lane height (<= 0 uses strategy default: 270 ROWS, 360 GRID).
@export var lane_height_override: float = 0.0

## Border gap in layout units around cells.
@export var cell_gap: float = 3.0

var strategy: Strategy = Strategy.ROWS
var current_spec: LayoutSpec = null
var ordered_players: Array[Player] = []

var _lane_scene: PackedScene = null
var _shared_world_2d: World2D = null
var _bg_rect: ColorRect = null
var _cells_layer: Control = null

## pid -> CellEntry
var _cells: Dictionary = {}
var _leftover_cards: Array[LeftoverCard] = []
var _leftover_title: String = "ONE-BUTTON PARTY"
var _leftover_lines: PackedStringArray = PackedStringArray()
var _last_window_scale: float = -1.0
var _last_size: Vector2 = Vector2.ZERO


func _ready() -> void:
	clip_contents = true
	_ensure_containers()
	resized.connect(_on_resized)


func _process(_delta: float) -> void:
	if current_spec == null:
		return
	var ws: float = get_window_pixel_scale()
	if not is_equal_approx(ws, _last_window_scale) or size != _last_size:
		_apply_layout_rects()
		_refresh_viewport_sizes()


# ---------------------------------------------------------------------------
# Pure Static Layout & 4K Sizing Math (unit-tested in G6)
# ---------------------------------------------------------------------------

## Orders players so pod-mates sit next to each other (pod_id, button_index, pid).
static func order_players_by_pod(players: Array[Player]) -> Array[Player]:
	var out: Array[Player] = players.duplicate()
	out.sort_custom(func(a: Player, b: Player) -> bool:
		var pod_a: int = a.pod_id if a.pod_id > 0 else 999
		var pod_b: int = b.pod_id if b.pod_id > 0 else 999
		if pod_a != pod_b:
			return pod_a < pod_b
		if a.button_index != b.button_index:
			return a.button_index < b.button_index
		return a.pid < b.pid
	)
	return out


## Computes grid columns, rows, cell size, origin, and ordered cell Rect2s for
## `player_count` players in `area_size` (default 1920x1080 layout units).
static func compute_layout(
	player_count: int,
	p_strategy: Strategy,
	area_size: Vector2 = Vector2(1920.0, 1080.0),
) -> LayoutSpec:
	var spec: LayoutSpec = LayoutSpec.new()
	spec.strategy = p_strategy
	spec.player_count = maxi(0, player_count)

	var safe_area: Vector2 = Vector2(maxf(64.0, area_size.x), maxf(64.0, area_size.y))
	var n: int = maxi(1, spec.player_count)

	if p_strategy == Strategy.ROWS:
		spec.cols = maxi(1, ceili(float(n) / float(MAX_ROWS_PER_COLUMN)))
		spec.rows = maxi(1, ceili(float(n) / float(spec.cols)))
		spec.cell_size = Vector2(safe_area.x / float(spec.cols), safe_area.y / float(spec.rows))
		spec.origin = Vector2.ZERO
	else:
		spec.cols = maxi(1, ceili(sqrt(float(n))))
		spec.rows = maxi(1, ceili(float(n) / float(spec.cols)))
		var cell_w: float = safe_area.x / float(spec.cols)
		var cell_h: float = safe_area.y / float(spec.rows)
		# Keep GRID cells landscape (16:9 for 2x1 -> 960x540 centered vertically,
		# while 5x4 stays 384x270 filling the full screen as specified in Section 5a).
		if float(spec.cols) > float(spec.rows) * 1.5:
			var max_h: float = cell_w * (9.0 / 16.0)
			if cell_h > max_h:
				cell_h = max_h
		spec.cell_size = Vector2(cell_w, cell_h)
		var used_size: Vector2 = Vector2(cell_w * float(spec.cols), cell_h * float(spec.rows))
		spec.origin = (safe_area - used_size) * 0.5

	spec.total_cells = spec.cols * spec.rows
	spec.leftover_cells = maxi(0, spec.total_cells - spec.player_count)
	spec.cell_rects = []

	if p_strategy == Strategy.ROWS:
		# Column-major order keeps pod-mates stacked vertically in the same column.
		for c: int in range(spec.cols):
			for r: int in range(spec.rows):
				var pos: Vector2 = spec.origin + Vector2(float(c) * spec.cell_size.x, float(r) * spec.cell_size.y)
				spec.cell_rects.append(Rect2(pos, spec.cell_size))
	else:
		# Row-major order reads left-to-right across the grid.
		for r: int in range(spec.rows):
			for c: int in range(spec.cols):
				var pos: Vector2 = spec.origin + Vector2(float(c) * spec.cell_size.x, float(r) * spec.cell_size.y)
				spec.cell_rects.append(Rect2(pos, spec.cell_size))

	return spec


## Computes real SubViewport pixel size and Camera2D zoom for a lane cell.
## Visible world height is always `lane_height` regardless of player count or DPI.
static func compute_viewport_and_camera(
	cell_layout_size: Vector2,
	window_scale: float,
	p_resolution_scale: float,
	lane_height: float,
) -> Dictionary:
	var eff_scale: float = maxf(0.1, window_scale * clampf(p_resolution_scale, 0.25, 1.0))
	var px_w: int = maxi(1, roundi(cell_layout_size.x * eff_scale))
	var px_h: int = maxi(1, roundi(cell_layout_size.y * eff_scale))
	var safe_lane_h: float = maxf(16.0, lane_height)
	var zoom_val: float = float(px_h) / safe_lane_h
	var visible_world_w: float = float(px_w) / zoom_val
	return {
		"pixel_size": Vector2i(px_w, px_h),
		"zoom": Vector2(zoom_val, zoom_val),
		"visible_world_size": Vector2(visible_world_w, safe_lane_h),
	}


## Maps a 2D world point inside a lane SubViewport to screen layout coordinates
## within `cell_rect` for a camera centered at `cam_center` and authored `lane_height`.
static func map_world_point_to_cell_screen(
	world_pos: Vector2,
	cam_center: Vector2,
	cell_rect: Rect2,
	lane_height: float,
) -> Vector2:
	var scale_px: float = cell_rect.size.y / maxf(1.0, lane_height)
	return cell_rect.get_center() + (world_pos - cam_center) * scale_px


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Builds the split-screen cells for `players` using `lane_scene` and `p_strategy`.
func setup_split_screen(
	players: Array[Player],
	lane_scene: PackedScene,
	p_strategy: Strategy = Strategy.ROWS,
	p_shared_world: bool = false,
	p_lane_height: float = 0.0,
) -> void:
	_ensure_containers()
	clear_cells()

	strategy = p_strategy
	_lane_scene = lane_scene
	shared_world = p_shared_world
	lane_height_override = p_lane_height
	ordered_players = order_players_by_pod(players)

	var area: Vector2 = _effective_area_size()
	current_spec = compute_layout(ordered_players.size(), strategy, area)

	if shared_world:
		_shared_world_2d = World2D.new()
	else:
		_shared_world_2d = null

	for i: int in range(ordered_players.size()):
		var p: Player = ordered_players[i]
		var entry: CellEntry = _create_player_cell(p, i)
		_cells[p.pid] = entry
		_cells_layer.add_child(entry.root_panel)

	for j: int in range(current_spec.leftover_cells):
		var card: LeftoverCard = _create_leftover_card()
		_leftover_cards.append(card)
		_cells_layer.add_child(card.panel)

	_apply_layout_rects()
	_refresh_viewport_sizes()
	_refresh_leftover_cards()
	layout_updated.emit(current_spec)


## Switches layout strategy (ROWS <-> GRID) while keeping existing lanes alive.
func set_strategy(p_strategy: Strategy) -> void:
	if strategy == p_strategy and current_spec != null:
		return
	if _lane_scene != null and not ordered_players.is_empty():
		setup_split_screen(ordered_players, _lane_scene, p_strategy, shared_world, lane_height_override)
	else:
		strategy = p_strategy


func clear_cells() -> void:
	_cells.clear()
	_leftover_cards.clear()
	_shared_world_2d = null
	if _cells_layer != null:
		for child: Node in _cells_layer.get_children():
			child.queue_free()


func get_lane(pid: int) -> Node:
	var entry: CellEntry = _cells.get(pid, null) as CellEntry
	return entry.lane_node if entry != null else null


func get_all_lanes() -> Dictionary:
	var out: Dictionary = {}
	for pid_var: Variant in _cells.keys():
		var entry: CellEntry = _cells[pid_var] as CellEntry
		if entry != null and entry.lane_node != null:
			out[int(pid_var)] = entry.lane_node
	return out


func get_authored_lane_height() -> float:
	if lane_height_override > 0.0:
		return lane_height_override
	return DEFAULT_ROW_LANE_HEIGHT if strategy == Strategy.ROWS else DEFAULT_GRID_LANE_HEIGHT


## Returns the screen-space rect (1920x1080 layout coords) of player `pid`'s lane display.
func get_cell_screen_rect(pid: int) -> Rect2:
	var entry: CellEntry = _cells.get(pid, null) as CellEntry
	if entry == null:
		return Rect2()
	if entry.texture_rect != null and entry.texture_rect.size.x > 1.0 and entry.texture_rect.size.y > 1.0:
		return entry.texture_rect.get_global_rect()
	if entry.root_panel != null and entry.root_panel.size.x > 1.0 and entry.root_panel.size.y > 1.0:
		var bw: float = 3.0 if ordered_players.size() > 16 else 4.0
		var pr: Rect2 = entry.root_panel.get_global_rect()
		return Rect2(pr.position + Vector2(bw, bw), Vector2(maxf(1.0, pr.size.x - bw * 2.0), maxf(1.0, pr.size.y - bw * 2.0)))
	return Rect2()


## Returns layout pixels per authored world unit inside player `pid`'s cell.
func get_world_scale_to_screen(pid: int) -> float:
	var cell_rect: Rect2 = get_cell_screen_rect(pid)
	if cell_rect.size.y <= 0.0:
		return 1.0
	return cell_rect.size.y / maxf(1.0, get_authored_lane_height())


## Maps a 2D world coordinate inside player `pid`'s lane to root screen layout coordinates.
func world_to_screen(pid: int, world_pos: Vector2) -> Vector2:
	var entry: CellEntry = _cells.get(pid, null) as CellEntry
	if entry == null:
		return Vector2.ZERO
	var cell_rect: Rect2 = get_cell_screen_rect(pid)
	var cam_center: Vector2 = entry.camera.get_screen_center_position() if entry.camera != null else Vector2.ZERO
	return map_world_point_to_cell_screen(world_pos, cam_center, cell_rect, get_authored_lane_height())


## Returns the real screen pixel scale (e.g. 1.0 at 1080p, 2.0 at 4K / Retina).
func get_window_pixel_scale() -> float:
	var vp: Viewport = get_viewport()
	if vp == null:
		return 1.0
	var tf_scale_v: Vector2 = vp.get_final_transform().get_scale()
	var tf_scale: float = maxf(tf_scale_v.x, tf_scale_v.y)
	var vis: Vector2 = vp.get_visible_rect().size
	var ratio_scale: float = 0.0
	if vis.x > 0.0 and vis.y > 0.0:
		ratio_scale = maxf(float(vp.size.x) / vis.x, float(vp.size.y) / vis.y)
	var best: float = maxf(tf_scale, ratio_scale)
	return best if best > 0.05 else 1.0


## Greys out a player's cell and overlays their placement badge (Section 5a).
func mark_eliminated(pid: int, placement: int, subtitle: String = "ELIMINATED") -> void:
	var entry: CellEntry = _cells.get(pid, null) as CellEntry
	if entry == null:
		return
	entry.is_eliminated = true
	entry.elim_overlay.visible = true
	entry.elim_rank_label.text = _ordinal(placement)
	entry.elim_sub_label.text = subtitle
	entry.texture_rect.modulate = Color(0.55, 0.56, 0.60, 1.0)
	entry.border_style.border_color = Color(0.45, 0.47, 0.52, 1.0)


func clear_eliminated(pid: int) -> void:
	var entry: CellEntry = _cells.get(pid, null) as CellEntry
	if entry == null:
		return
	entry.is_eliminated = false
	entry.elim_overlay.visible = false
	entry.texture_rect.modulate = Color.WHITE
	if entry.player != null:
		entry.border_style.border_color = entry.player.color


func is_eliminated(pid: int) -> bool:
	var entry: CellEntry = _cells.get(pid, null) as CellEntry
	return entry.is_eliminated if entry != null else false


## Updates text displayed inside any leftover cells (logo / live leaderboard).
func set_leftover_info(title_text: String, lines: PackedStringArray = PackedStringArray()) -> void:
	_leftover_title = title_text
	_leftover_lines = lines
	_refresh_leftover_cards()


## Returns runtime layout & 4K pixel metrics for benchmarking and automated tests.
func get_metrics() -> Dictionary:
	var ws: float = get_window_pixel_scale()
	var cell_sz: Vector2 = current_spec.cell_size if current_spec != null else Vector2.ZERO
	var inner_sz: Vector2 = _inner_viewport_layout_size(cell_sz)
	var calc: Dictionary = compute_viewport_and_camera(inner_sz, ws, resolution_scale, get_authored_lane_height())
	var px_sz: Vector2i = calc["pixel_size"] as Vector2i
	var count: int = _cells.size()
	return {
		"strategy": "ROWS" if strategy == Strategy.ROWS else "GRID",
		"player_count": count,
		"cols": current_spec.cols if current_spec != null else 0,
		"rows": current_spec.rows if current_spec != null else 0,
		"leftover_cells": current_spec.leftover_cells if current_spec != null else 0,
		"cell_layout_size": cell_sz,
		"viewport_pixel_size": px_sz,
		"window_scale": ws,
		"resolution_scale": resolution_scale,
		"camera_zoom": calc["zoom"] as Vector2,
		"visible_world_size": calc["visible_world_size"] as Vector2,
		"total_shaded_pixels": px_sz.x * px_sz.y * count,
	}


# ---------------------------------------------------------------------------
# Internal Cell Creation & Synchronization
# ---------------------------------------------------------------------------

func _ensure_containers() -> void:
	if _bg_rect == null:
		_bg_rect = ColorRect.new()
		_bg_rect.name = "Backdrop"
		_bg_rect.color = BG_COLOR
		_bg_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(_bg_rect)
	if _cells_layer == null:
		_cells_layer = Control.new()
		_cells_layer.name = "CellsLayer"
		_cells_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(_cells_layer)


func _create_player_cell(p: Player, index: int) -> CellEntry:
	var entry: CellEntry = CellEntry.new()
	entry.pid = p.pid
	entry.player = p
	entry.cell_index = index

	var border_w: int = 3 if ordered_players.size() > 16 else 4
	entry.border_style = StyleBoxFlat.new()
	entry.border_style.bg_color = Color(0.10, 0.11, 0.14, 1.0)
	entry.border_style.border_color = p.color
	entry.border_style.set_border_width_all(border_w)
	entry.border_style.set_corner_radius_all(6)
	entry.border_style.content_margin_left = border_w
	entry.border_style.content_margin_right = border_w
	entry.border_style.content_margin_top = border_w
	entry.border_style.content_margin_bottom = border_w

	entry.root_panel = PanelContainer.new()
	entry.root_panel.name = "Cell_P%d" % p.number
	entry.root_panel.clip_contents = true
	entry.root_panel.add_theme_stylebox_override("panel", entry.border_style)

	entry.viewport_holder = Control.new()
	entry.viewport_holder.name = "ViewportHolder"
	entry.viewport_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	entry.viewport_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	entry.viewport_holder.clip_contents = true
	entry.root_panel.add_child(entry.viewport_holder)

	entry.sub_viewport = SubViewport.new()
	entry.sub_viewport.name = "LaneViewport"
	entry.sub_viewport.disable_3d = true
	entry.sub_viewport.transparent_bg = false
	if shared_world and _shared_world_2d != null:
		entry.sub_viewport.world_2d = _shared_world_2d
	else:
		entry.sub_viewport.world_2d = World2D.new()
	entry.sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	entry.sub_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	entry.viewport_holder.add_child(entry.sub_viewport)

	entry.texture_rect = TextureRect.new()
	entry.texture_rect.name = "LaneDisplay"
	entry.texture_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	entry.texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	entry.texture_rect.stretch_mode = TextureRect.STRETCH_SCALE
	entry.texture_rect.texture = entry.sub_viewport.get_texture()
	entry.texture_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	entry.viewport_holder.add_child(entry.texture_rect)

	# Instantiate lane scene inside this player's SubViewport
	if _lane_scene != null:
		var lane: Node = _lane_scene.instantiate()
		entry.lane_node = lane
		entry.sub_viewport.add_child(lane)
		entry.camera = _find_or_create_camera(lane, entry.sub_viewport)
		if lane.has_method("setup_lane"):
			var inner_sz: Vector2 = _inner_viewport_layout_size(current_spec.cell_size)
			var calc: Dictionary = compute_viewport_and_camera(inner_sz, get_window_pixel_scale(), resolution_scale, get_authored_lane_height())
			var vis_w: float = (calc["visible_world_size"] as Vector2).x
			lane.call("setup_lane", p, get_authored_lane_height(), vis_w)

	# Compact player identity badge anchored at top-left (color dot + pod hat + #number)
	var compact: bool = ordered_players.size() > 16
	entry.badge_style = StyleBoxFlat.new()
	entry.badge_style.bg_color = BADGE_BG
	entry.badge_style.border_color = p.color
	entry.badge_style.set_border_width_all(2)
	entry.badge_style.set_corner_radius_all(8)
	entry.badge_style.content_margin_left = 6
	entry.badge_style.content_margin_right = 8
	entry.badge_style.content_margin_top = 2
	entry.badge_style.content_margin_bottom = 2

	entry.badge_panel = PanelContainer.new()
	entry.badge_panel.name = "PlayerBadge"
	entry.badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	entry.badge_panel.position = Vector2(6, 5)
	entry.badge_panel.add_theme_stylebox_override("panel", entry.badge_style)
	entry.viewport_holder.add_child(entry.badge_panel)

	var bh: HBoxContainer = HBoxContainer.new()
	bh.alignment = BoxContainer.ALIGNMENT_CENTER
	bh.add_theme_constant_override("separation", 5)
	entry.badge_panel.add_child(bh)

	var dot: Panel = Panel.new()
	var dot_sz: float = 12.0 if compact else 15.0
	dot.custom_minimum_size = Vector2(dot_sz, dot_sz)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var dot_st: StyleBoxFlat = StyleBoxFlat.new()
	dot_st.bg_color = p.color
	dot_st.border_color = INK_DARK
	dot_st.set_border_width_all(1)
	dot_st.set_corner_radius_all(roundi(dot_sz * 0.5))
	dot.add_theme_stylebox_override("panel", dot_st)
	bh.add_child(dot)

	entry.hat_icon = TextureRect.new()
	var hat_sz: float = 22.0 if compact else 28.0
	entry.hat_icon.custom_minimum_size = Vector2(hat_sz, hat_sz)
	entry.hat_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	entry.hat_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	entry.hat_icon.texture = Players.get_hat_texture(p.hat_id) if Players != null else null
	entry.hat_icon.visible = entry.hat_icon.texture != null
	bh.add_child(entry.hat_icon)

	entry.num_label = Label.new()
	entry.num_label.text = "#%d" % p.number
	entry.num_label.add_theme_font_override("font", FONT_BOLD)
	entry.num_label.add_theme_font_size_override("font_size", 15 if compact else 18)
	entry.num_label.add_theme_color_override("font_color", INK_DARK)
	bh.add_child(entry.num_label)

	# Elimination grey-out overlay (hidden until mark_eliminated is called)
	entry.elim_overlay = ColorRect.new()
	entry.elim_overlay.name = "ElimOverlay"
	entry.elim_overlay.color = ELIM_OVERLAY_COLOR
	entry.elim_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	entry.elim_overlay.visible = false
	entry.elim_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	entry.viewport_holder.add_child(entry.elim_overlay)

	var ec: CenterContainer = CenterContainer.new()
	ec.set_anchors_preset(Control.PRESET_FULL_RECT)
	entry.elim_overlay.add_child(ec)

	var ev: VBoxContainer = VBoxContainer.new()
	ev.alignment = BoxContainer.ALIGNMENT_CENTER
	ev.add_theme_constant_override("separation", 2)
	ec.add_child(ev)

	entry.elim_rank_label = Label.new()
	entry.elim_rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	entry.elim_rank_label.add_theme_font_override("font", FONT_BOLD)
	entry.elim_rank_label.add_theme_font_size_override("font_size", 28 if compact else 38)
	entry.elim_rank_label.add_theme_color_override("font_color", Color.WHITE)
	entry.elim_rank_label.add_theme_color_override("font_outline_color", INK_DARK)
	entry.elim_rank_label.add_theme_constant_override("outline_size", 5)
	ev.add_child(entry.elim_rank_label)

	entry.elim_sub_label = Label.new()
	entry.elim_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	entry.elim_sub_label.add_theme_font_size_override("font_size", 14 if compact else 17)
	entry.elim_sub_label.add_theme_color_override("font_color", Color(0.92, 0.94, 0.96, 0.95))
	ev.add_child(entry.elim_sub_label)

	return entry


func _create_leftover_card() -> LeftoverCard:
	var card: LeftoverCard = LeftoverCard.new()
	var st: StyleBoxFlat = StyleBoxFlat.new()
	st.bg_color = LEFTOVER_BG
	st.border_color = LEFTOVER_BORDER
	st.set_border_width_all(2)
	st.set_corner_radius_all(6)
	st.content_margin_left = 14
	st.content_margin_right = 14
	st.content_margin_top = 10
	st.content_margin_bottom = 10

	card.panel = PanelContainer.new()
	card.panel.name = "LeftoverCell"
	card.panel.clip_contents = true
	card.panel.add_theme_stylebox_override("panel", st)

	var cc: CenterContainer = CenterContainer.new()
	card.panel.add_child(cc)

	var v: VBoxContainer = VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 4)
	cc.add_child(v)

	card.title_label = Label.new()
	card.title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card.title_label.add_theme_font_override("font", FONT_BOLD)
	card.title_label.add_theme_font_size_override("font_size", 22)
	card.title_label.add_theme_color_override("font_color", TEXT_LIGHT)
	v.add_child(card.title_label)

	card.body_label = Label.new()
	card.body_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card.body_label.add_theme_font_size_override("font_size", 15)
	card.body_label.add_theme_color_override("font_color", TEXT_MUTED)
	v.add_child(card.body_label)

	return card


func _refresh_leftover_cards() -> void:
	var body_txt: String = "\n".join(_leftover_lines)
	if body_txt == "":
		var alive: int = 0
		for entry_var: Variant in _cells.values():
			if not (entry_var as CellEntry).is_eliminated:
				alive += 1
		body_txt = "%d / %d Active  ·  %s" % [alive, _cells.size(), "ROWS" if strategy == Strategy.ROWS else "GRID"]

	for card: LeftoverCard in _leftover_cards:
		if card.title_label != null:
			card.title_label.text = _leftover_title
		if card.body_label != null:
			card.body_label.text = body_txt


func _find_or_create_camera(lane: Node, vp: SubViewport) -> Camera2D:
	if lane.has_method("get_lane_camera"):
		var cam_var: Variant = lane.call("get_lane_camera")
		if cam_var is Camera2D:
			var cam: Camera2D = cam_var as Camera2D
			cam.make_current()
			return cam
	var found: Camera2D = _search_camera(lane)
	if found != null:
		found.make_current()
		return found
	var fallback: Camera2D = Camera2D.new()
	fallback.name = "AutoLaneCamera"
	vp.add_child(fallback)
	fallback.make_current()
	return fallback


func _search_camera(node: Node) -> Camera2D:
	if node is Camera2D:
		return node as Camera2D
	for child: Node in node.get_children():
		var found: Camera2D = _search_camera(child)
		if found != null:
			return found
	return null


func _effective_area_size() -> Vector2:
	if size.x >= 64.0 and size.y >= 64.0:
		return size
	var vp: Viewport = get_viewport()
	if vp != null:
		var vis: Vector2 = vp.get_visible_rect().size
		if vis.x >= 64.0 and vis.y >= 64.0:
			return vis
	return Vector2(1920.0, 1080.0)


func _inner_viewport_layout_size(cell_sz: Vector2) -> Vector2:
	var border_w: float = 3.0 if ordered_players.size() > 16 else 4.0
	var pad: float = cell_gap + border_w * 2.0
	return Vector2(maxf(16.0, cell_sz.x - pad), maxf(16.0, cell_sz.y - pad))


func _apply_layout_rects() -> void:
	if current_spec == null:
		return
	var area: Vector2 = _effective_area_size()
	_last_size = area
	current_spec = compute_layout(ordered_players.size(), strategy, area)

	var half_gap: float = cell_gap * 0.5
	for i: int in range(ordered_players.size()):
		var pid: int = ordered_players[i].pid
		var entry: CellEntry = _cells.get(pid, null) as CellEntry
		if entry == null or i >= current_spec.cell_rects.size():
			continue
		var r: Rect2 = current_spec.cell_rects[i].grow(-half_gap)
		entry.root_panel.position = r.position
		entry.root_panel.size = Vector2(maxf(16.0, r.size.x), maxf(16.0, r.size.y))

	for j: int in range(_leftover_cards.size()):
		var rect_idx: int = ordered_players.size() + j
		if rect_idx >= current_spec.cell_rects.size():
			break
		var r: Rect2 = current_spec.cell_rects[rect_idx].grow(-half_gap)
		var card: LeftoverCard = _leftover_cards[j]
		card.panel.position = r.position
		card.panel.size = Vector2(maxf(16.0, r.size.x), maxf(16.0, r.size.y))


func _refresh_viewport_sizes() -> void:
	if current_spec == null:
		return
	var ws: float = get_window_pixel_scale()
	_last_window_scale = ws
	var lane_h: float = get_authored_lane_height()
	var inner_sz: Vector2 = _inner_viewport_layout_size(current_spec.cell_size)
	var calc: Dictionary = compute_viewport_and_camera(inner_sz, ws, resolution_scale, lane_h)
	var px_size: Vector2i = calc["pixel_size"] as Vector2i
	var cam_zoom: Vector2 = calc["zoom"] as Vector2
	var vis_world: Vector2 = calc["visible_world_size"] as Vector2

	for entry_var: Variant in _cells.values():
		var entry: CellEntry = entry_var as CellEntry
		if entry == null or entry.sub_viewport == null:
			continue
		if entry.sub_viewport.size != px_size:
			entry.sub_viewport.size = px_size
		if entry.camera != null:
			entry.camera.zoom = cam_zoom
		if entry.lane_node != null and entry.lane_node.has_method("on_lane_viewport_resized"):
			entry.lane_node.call("on_lane_viewport_resized", vis_world.x, vis_world.y)


func _on_resized() -> void:
	if current_spec == null:
		return
	_apply_layout_rects()
	_refresh_viewport_sizes()


static func _ordinal(n: int) -> String:
	var mod100: int = n % 100
	if mod100 >= 11 and mod100 <= 13:
		return "%dth" % n
	match n % 10:
		1:
			return "%dst" % n
		2:
			return "%dnd" % n
		3:
			return "%drd" % n
		_:
			return "%dth" % n
