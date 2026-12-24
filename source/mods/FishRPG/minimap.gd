extends Control
# Square minimap: each zone is photographed once from above (from a private copy of its
# meshes, so the game view is never touched) and the part around the player is shown.

const SIZE = 230.0
const VIEW = 90.0          # world units across the minimap
const BORDER = Color("d5aa73")
const SEA = Color("3d6f8f")
const WATER = Color("4f8fb0")
const INDOORS = Color("101c31")

var cache = {}             # zone name -> {texture, area (Rect2 in world x/z)}
var zone_name = ""
var at = Vector2.ZERO
var facing = Vector2(0, -1)
var busy = false


func _init():
	rect_min_size = Vector2(SIZE, SIZE)
	rect_size = rect_min_size
	rect_position = Vector2(16, 16)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func track(zone, position, forward):
	at = Vector2(position.x, position.z)
	facing = Vector2(forward.x, forward.z).normalized()
	zone_name = str(zone.name)
	if not cache.has(zone_name) and not busy:
		_photograph(zone)
	update()


func _meshes(zone):
	var found = []
	var stack = [zone]
	while not stack.empty():
		var node = stack.pop_back()
		if node is Spatial and not node.visible:
			continue
		for child in node.get_children():
			stack.append(child)
		if (node is MeshInstance and node.mesh != null) or (node is MultiMeshInstance and node.multimesh != null):
			found.append(node)
	return found


func _photograph(zone):
	busy = true
	var name = zone_name
	var viewport = Viewport.new()
	viewport.own_world = true
	viewport.render_target_v_flip = true
	viewport.render_target_update_mode = Viewport.UPDATE_DISABLED

	var flat = SpatialMaterial.new()
	flat.flags_unshaded = true
	flat.albedo_color = WATER
	var bounds = null
	var back = SEA
	for node in _meshes(zone):
		var path = str(zone.get_path_to(node)).to_lower()
		# the open sea is the background colour
		if "ocean" in path:
			continue
		var box = node.global_transform.xform(node.get_aabb())
		# the dome around an indoor room would hide it
		if min(box.size.x, min(box.size.y, box.size.z)) > 100.0:
			back = INDOORS
			continue
		var copy
		if node is MeshInstance:
			copy = MeshInstance.new()
			copy.mesh = node.mesh
			for i in node.get_surface_material_count():
				copy.set_surface_material(i, node.get_surface_material(i))
		else:
			copy = MultiMeshInstance.new()
			copy.multimesh = node.multimesh
		copy.material_override = flat if "water" in path else node.material_override
		copy.transform = node.global_transform
		viewport.add_child(copy)
		# seabeds and sky shells would stretch the picture far past the land
		if max(box.size.x, box.size.z) < 800.0:
			bounds = box if bounds == null else bounds.merge(box)
	if bounds == null:
		viewport.free()
		busy = false
		cache[name] = {"texture": null, "area": Rect2(), "back": back}
		return

	var side = max(bounds.size.x, bounds.size.z) + 4.0
	var middle = bounds.position + bounds.size * 0.5
	var pixels = int(clamp(side * 6.0, 512.0, 2048.0))
	viewport.size = Vector2(pixels, pixels)
	var environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = back
	environment.ambient_light_color = Color.white
	environment.ambient_light_energy = 0.8
	var camera = Camera.new()
	camera.environment = environment
	camera.projection = Camera.PROJECTION_ORTHOGONAL
	camera.size = side
	camera.far = bounds.size.y + 40.0
	viewport.add_child(camera)
	camera.transform = Transform(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(middle.x, bounds.end.y + 20.0, middle.z))
	add_child(viewport)
	camera.current = true
	viewport.render_target_update_mode = Viewport.UPDATE_ONCE
	for i in 3:
		yield(get_tree(), "idle_frame")
	var image = viewport.get_texture().get_data()
	var texture = null
	if image != null and not image.is_empty():
		texture = ImageTexture.new()
		texture.create_from_image(image, Texture.FLAG_FILTER)
	cache[name] = {"texture": texture, "back": back, "area": Rect2(middle.x - side * 0.5, middle.z - side * 0.5, side, side)}
	viewport.queue_free()
	busy = false
	update()


func _draw():
	var inner = Rect2(Vector2.ZERO, rect_size)
	var map = cache.get(zone_name, {})
	draw_rect(inner, map.get("back", SEA))
	if map.get("texture") != null:
		var area = map.area
		# small places like rooms and the tiny island are zoomed in
		var view = clamp(area.size.x * 1.25, 24.0, VIEW)
		var seen = Rect2(at - Vector2(view, view) * 0.5, Vector2(view, view))
		var shared = seen.clip(area)
		if shared.size.x > 0 and shared.size.y > 0:
			var texels = map.texture.get_size().x / area.size.x
			var scale = SIZE / view
			draw_texture_rect_region(map.texture,
				Rect2((shared.position - seen.position) * scale, shared.size * scale),
				Rect2((shared.position - area.position) * texels, shared.size * texels))
	# the player: an arrow in the middle, pointing where they face (north is up)
	var centre = rect_size * 0.5
	var side = Vector2(-facing.y, facing.x)
	var arrow = PoolVector2Array([centre + facing * 13.0, centre - facing * 8.0 + side * 8.0,
		centre - facing * 3.0, centre - facing * 8.0 - side * 8.0])
	draw_colored_polygon(arrow, Color("ffeed5"))
	arrow.append(arrow[0])
	draw_polyline(arrow, Color("101c31"), 2.0, true)
	draw_rect(Rect2(Vector2(1.5, 1.5), rect_size - Vector2(3, 3)), Color("101c31"), false, 6.0)
	draw_rect(Rect2(Vector2(1.5, 1.5), rect_size - Vector2(3, 3)), BORDER, false, 3.0)
