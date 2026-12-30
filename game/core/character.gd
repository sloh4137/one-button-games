@tool
class_name PartyCharacter
extends Node2D
## Shared character visual used across join screen, mini-games, and scoreboard.
##
## Layers (bottom to top):
##   BodySprite (tinted by player_color; black outlines stay black)
##   FaceSprite (optional untinted overlay for white eye rings / expressions)
##   HatSprite  (untinted, attached to HatAnchor at top of head)
##
## Origin (0, 0) is the character's feet on the ground line.
## Default Visual scale (0.5) renders 512x512 source art at 256x256 layout units
## (= 512x512 native pixels on a 4K TV).

const BASE_HAT_ANCHOR: Vector2 = Vector2(0.0, -320.0)

@export var player_color: Color = Color.WHITE:
	set(value):
		player_color = value
		_apply_color()

@export var hat_texture: Texture2D = null:
	set(value):
		hat_texture = value
		_apply_hat()

@export_range(0, 64) var player_number: int = 0:
	set(value):
		player_number = value
		_apply_number()

@export var body_frames: SpriteFrames = null:
	set(value):
		body_frames = value
		_apply_frames()

@export var face_frames: SpriteFrames = null:
	set(value):
		face_frames = value
		_apply_frames()

@export var initial_animation: StringName = &"idle"

## Optional per-animation hat nudges in 512x512 source pixels:
## e.g. { &"idle": [Vector2(0, 0), Vector2(-1.35, 9.5)] }
@export var hat_frame_offsets: Dictionary = {}

@onready var visual: Node2D = $Visual
@onready var body_sprite: AnimatedSprite2D = $Visual/BodySprite
@onready var face_sprite: AnimatedSprite2D = get_node_or_null("Visual/FaceSprite") as AnimatedSprite2D
@onready var hat_anchor: Marker2D = $Visual/HatAnchor
@onready var hat_sprite: Sprite2D = $Visual/HatAnchor/HatSprite
@onready var number_label: Label = $NumberLabel


func _ready() -> void:
	if not body_sprite.frame_changed.is_connected(_on_body_frame_changed):
		body_sprite.frame_changed.connect(_on_body_frame_changed)
	_apply_frames()
	_apply_color()
	_apply_hat()
	_apply_number()
	if initial_animation != &"":
		play_anim(initial_animation)
		if Engine.is_editor_hint():
			body_sprite.stop()
			if face_sprite != null:
				face_sprite.stop()


func play_anim(anim_name: StringName) -> void:
	if not is_node_ready():
		initial_animation = anim_name
		return
	if body_sprite.sprite_frames != null and body_sprite.sprite_frames.has_animation(anim_name):
		body_sprite.play(anim_name)
	if face_sprite != null:
		if face_sprite.sprite_frames != null and face_sprite.sprite_frames.has_animation(anim_name):
			face_sprite.visible = true
			face_sprite.play(anim_name)
		else:
			face_sprite.stop()
			face_sprite.visible = false
	_update_hat_offset()


func set_hat_by_name(hat_name: String) -> void:
	for ext: String in ["svg", "png"]:
		var path: String = "res://art/hats/hat_%s.%s" % [hat_name, ext]
		if ResourceLoader.exists(path):
			hat_texture = load(path) as Texture2D
			return
	push_warning("PartyCharacter: Hat texture not found for '%s' (.svg/.png)" % hat_name)


func set_facing(facing_left: bool) -> void:
	if not is_node_ready():
		return
	var abs_x: float = absf(visual.scale.x)
	visual.scale.x = -abs_x if facing_left else abs_x


func _apply_color() -> void:
	if not is_node_ready():
		return
	body_sprite.modulate = player_color


func _apply_hat() -> void:
	if not is_node_ready():
		return
	hat_sprite.texture = hat_texture
	hat_sprite.visible = hat_texture != null
	if hat_texture != null:
		hat_sprite.offset = hat_offset_for_texture(hat_texture)


## Computes HatSprite.offset so both legacy 256x256 hats (head anchor at y=192)
## and 512x512 character-template hats (head anchor at y=144) align 1:1 with HatAnchor.
static func hat_offset_for_texture(tex: Texture2D) -> Vector2:
	if tex == null:
		return Vector2(0.0, -64.0)
	var sz: Vector2 = tex.get_size()
	if sz.y >= 384.0:
		return Vector2(0.0, sz.y * 0.5 - sz.y * (144.0 / 512.0))
	return Vector2(0.0, sz.y * 0.5 - sz.y * (192.0 / 256.0))


func _apply_number() -> void:
	if not is_node_ready():
		return
	if player_number > 0:
		number_label.text = str(player_number)
		number_label.visible = true
	else:
		number_label.visible = false


func _apply_frames() -> void:
	if not is_node_ready():
		return
	if body_frames != null:
		body_sprite.sprite_frames = body_frames
	if face_sprite != null:
		face_sprite.sprite_frames = face_frames
		if face_frames == null:
			face_sprite.visible = false


func _on_body_frame_changed() -> void:
	if face_sprite != null and face_sprite.visible and face_sprite.sprite_frames != null and body_sprite.sprite_frames != null:
		var anim_name: StringName = body_sprite.animation
		if face_sprite.sprite_frames.has_animation(anim_name):
			var fc: int = face_sprite.sprite_frames.get_frame_count(anim_name)
			if fc > 1 and fc == body_sprite.sprite_frames.get_frame_count(anim_name):
				face_sprite.frame = body_sprite.frame
	_update_hat_offset()


func _update_hat_offset() -> void:
	if not is_node_ready():
		return
	var nudge: Vector2 = Vector2.ZERO
	var anim_key: Variant = body_sprite.animation
	var offsets_variant: Variant = hat_frame_offsets.get(anim_key, null)
	if offsets_variant == null:
		offsets_variant = hat_frame_offsets.get(String(anim_key), null)
	if offsets_variant is Array:
		var offsets: Array = offsets_variant as Array
		if body_sprite.frame >= 0 and body_sprite.frame < offsets.size():
			var item: Variant = offsets[body_sprite.frame]
			if item is Vector2:
				nudge = item as Vector2
	hat_anchor.position = BASE_HAT_ANCHOR + nudge
