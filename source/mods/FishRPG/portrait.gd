extends Control
# A round portrait: a copy of a player's model, standing idle in its own little world.

const SIZE = 104.0
const RING = Color(0.55, 1.0, 1.0)
const BACK = Color("c4eef2")
const VIEW = 2.9           # world units across the picture at normal size
const LIFT = 0.9           # aim this far above the hips, so hats fit

var viewport = null
var camera = null
var model = null
var shown = null


func _init():
	rect_min_size = Vector2(SIZE, SIZE)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready():
	viewport = Viewport.new()
	viewport.size = Vector2(256, 256)
	viewport.own_world = true
	viewport.transparent_bg = true
	viewport.render_target_v_flip = true
	viewport.handle_input_locally = false
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = Viewport.UPDATE_DISABLED
	add_child(viewport)
	var env = WorldEnvironment.new()
	env.environment = load("res://Assets/world_env.tres")
	viewport.add_child(env)
	camera = Camera.new()
	viewport.add_child(camera)
	camera.projection = Camera.PROJECTION_ORTHOGONAL
	camera.size = VIEW
	camera.current = true

	var picture = TextureRect.new()
	picture.expand = true
	picture.rect_size = Vector2(SIZE, SIZE)
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	picture.texture = viewport.get_texture()
	var shader = Shader.new()
	shader.code = """shader_type canvas_item;
uniform vec4 ring : hint_color;
uniform vec4 back : hint_color;
void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	vec4 model = texture(TEXTURE, UV);
	vec3 color = mix(back.rgb, model.rgb, model.a);
	color = mix(color, ring.rgb, smoothstep(0.88, 0.91, r));
	COLOR = vec4(color, 1.0 - smoothstep(0.97, 1.0, r));
}"""
	var material = ShaderMaterial.new()
	material.shader = shader
	material.set_shader_param("ring", RING)
	material.set_shader_param("back", BACK)
	picture.material = material
	add_child(picture)


func show_look(cosmetics):
	if not cosmetics is Dictionary or cosmetics.empty():
		return
	if shown != null and shown.hash() == cosmetics.hash() and is_instance_valid(model):
		return
	if not is_instance_valid(model):
		model = load("res://Scenes/Entities/Player/player.tscn").instance()
		model.controlled = false
		model.dead_actor = true
		model.delete_on_owner_disconnect = false
		viewport.add_child(model)
		# a picture, not a player: keep it out of the player lists and stop it falling
		model.remove_from_group("player")
		model.remove_from_group("actor")
		model.set_physics_process(false)
		model.set_process(false)
		# nothing else would hide the bobber and the other fishing markers
		for child in model.get_children():
			if child is Spatial and child.name != "body":
				child.visible = false
	shown = cosmetics.duplicate(true)
	model._update_cosmetics(cosmetics.duplicate(true))
	# the face starts out blushing; the game normally hides that unless you're drunk
	model.face._show_blush(false)


# Point the camera from where the character's own bones are, so it is in front of
# them and at the right height however the copy ends up turned or placed.
func _aim():
	if not is_instance_valid(model):
		return
	var skeleton = model.get_node_or_null("body/player_body/Armature/Skeleton")
	if skeleton == null:
		return
	var hips = skeleton.find_bone("pelvis")
	var left = skeleton.find_bone("arm.l")
	var right = skeleton.find_bone("arm.r")
	if hips < 0 or left < 0 or right < 0:
		return
	var space = skeleton.global_transform
	var across = space.xform(skeleton.get_bone_global_pose(right).origin) - space.xform(skeleton.get_bone_global_pose(left).origin)
	across.y = 0
	if across.length() < 0.001:
		return
	var front = Vector3.UP.cross(across.normalized())
	var size = space.basis.y.length()
	var target = space.xform(skeleton.get_bone_global_pose(hips).origin) + Vector3.UP * LIFT * size
	camera.size = VIEW * size
	camera.look_at_from_position(target + front * 6.0, target, Vector3.UP)


func _process(_delta):
	_aim()
	var mode = Viewport.UPDATE_ALWAYS if is_visible_in_tree() else Viewport.UPDATE_DISABLED
	if viewport.render_target_update_mode != mode:
		viewport.render_target_update_mode = mode
