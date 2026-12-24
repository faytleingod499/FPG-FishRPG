extends Control
# Square minimap: each zone is photographed once from above (from a private copy of its
# meshes, so the game view is never touched) and the part around the player is shown.

const SIZE = 230.0
const VIEW = 90.0          # world units across the minimap
const BORDER = Color(0.55, 1.0, 1.0, 0.9)
const SEA = Color("3d6f8f")
const WATER = Color("4f8fb0")
const INDOORS = Color("0f1f2e")
const CHECK_MS = 1000      # pause between looks for changes to the map (snow on or off)
const PER_FRAME = 150      # nodes looked at per frame, so the check never causes a hitch

var cache = {}             # zone name -> {texture, area (Rect2 in world x/z)}
var zone_name = ""
var at = Vector2.ZERO
var facing = Vector2(0, -1)
var busy = false
var next_check = 0
var to_visit = []          # the check in progress, spread over frames
var seen = []
var checking = ""
var pending = 0            # a changed look, waiting to be seen a second time


func _init():
	rect_min_size = Vector2(SIZE, SIZE)
	rect_size = rect_min_size
	rect_position = Vector2(16, 16)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func track(zone, position, forward):
	at = Vector2(position.x, position.z)
	facing = Vector2(forward.x, forward.z).normalized()
	zone_name = str(zone.name)
	if not busy:
		if not cache.has(zone_name):
			_photograph(zone)
		else:
			_check(zone)
	update()


func _meshes(zone):
	var found = []
	var stack = [zone]
	while not stack.empty():
		_visit(stack.pop_back(), stack, found)
	return found


func _visit(node, stack, found):
	# the wind streaks come and go all the time
	if node.name == "particles":
		return
	# The game hides water and props while they're off screen; they're still part of the map.
	if node is Spatial and not node.visible and not node.has_method("_screen_exited"):
		return
	for child in node.get_children():
		stack.append(child)
	if (node is MeshInstance and node.mesh != null) or (node is MultiMeshInstance and node.multimesh != null):
		found.append(node)


# The look changes whenever a mesh is added, removed, hidden or given another material.
func _note(node, into):
	into.append(node.get_instance_id())
	var mesh = node.mesh if node is MeshInstance else node.multimesh.mesh
	var materials = [node.material_override]
	if node is MeshInstance:
		for i in node.get_surface_material_count():
			materials.append(node.get_surface_material(i))
	elif mesh != null:
		for i in mesh.get_surface_count():
			materials.append(mesh.surface_get_material(i))
	for material in materials:
		into.append(material.get_instance_id() if material != null else 0)


func _look(nodes):
	var ids = []
	for node in nodes:
		_note(node, ids)
	return ids.hash()


func _check(zone):
	if checking != zone_name:
		to_visit = []
		checking = zone_name
		next_check = 0
	if to_visit.empty():
		if OS.get_ticks_msec() < next_check:
			return
		to_visit = [zone]
		seen = []
	var found = []
	for i in PER_FRAME:
		if to_visit.empty():
			break
		var node = to_visit.pop_back()
		if is_instance_valid(node):
			_visit(node, to_visit, found)
	for node in found:
		_note(node, seen)
	if to_visit.empty():
		next_check = OS.get_ticks_msec() + CHECK_MS
		var look = seen.hash()
		# only a change that stays: passing effects must not retake the picture over and over
		if look != cache[zone_name].look and look == pending:
			_photograph(zone) # the old picture stays up until the new one is ready
		pending = look


# by its name, by the game's water script above it, or by its material's file
func _is_water(node, zone):
	if "water" in str(zone.get_path_to(node)).to_lower():
		return true
	var up = node
	while up != null and up != zone:
		if up.has_method("_mat_check"):
			return true
		up = up.get_parent()
	for material in _materials(node):
		var file = material.resource_path
		if material is ShaderMaterial and material.shader != null:
			file += " " + material.shader.resource_path
		if "water" in file.to_lower():
			return true
	return false


func _materials(node):
	var mesh = node.mesh if node is MeshInstance else node.multimesh.mesh
	var found = [node.material_override]
	if node is MeshInstance:
		for i in node.get_surface_material_count():
			found.append(node.get_surface_material(i))
	if mesh != null:
		for i in mesh.get_surface_count():
			found.append(mesh.surface_get_material(i))
	# an empty slot doesn't compare equal to null inside an array, so test each one
	var real = []
	for material in found:
		if material != null:
			real.append(material)
	return real


# A list of the big flat surfaces and the water, to find out what a player's map is
# made of when it comes out wrong. Rewritten each time the main map is photographed.
func _report(zone, nodes):
	var lines = ["FishRPG minimap report", "zone " + str(zone.get_path())]
	for node in nodes:
		var box = node.global_transform.xform(node.get_aabb())
		if box.size.y > 1.0 or max(box.size.x, box.size.z) < 6.0 or "ocean" in str(zone.get_path_to(node)).to_lower():
			continue
		var files = []
		for material in _materials(node):
			var file = material.resource_path
			if material is ShaderMaterial and material.shader != null:
				file += " shader=" + material.shader.resource_path
			elif material is SpatialMaterial:
				file += " color=" + material.albedo_color.to_html(false)
			files.append(file)
		lines.append("mesh %s | water=%s shown=%s y=%.1f size=%.0fx%.0f at=%.0f,%.0f | %s" % [zone.get_path_to(node), _is_water(node, zone), node.is_visible_in_tree(), box.position.y, box.size.x, box.size.z, box.position.x, box.position.z, files])
	for group in ["water", "valid_water"]:
		for node in get_tree().get_nodes_in_group(group):
			lines.append("%s %s" % [group, node.get_path()])
	var file = File.new()
	if file.open("user://fishrpg_minimap.txt", File.WRITE) == OK:
		for line in lines:
			file.store_line(line)
		file.close()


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
	var nodes = _meshes(zone)
	var look = _look(nodes)
	if name == "main_zone":
		_report(zone, nodes)
	for node in nodes:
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
		copy.material_override = flat if _is_water(node, zone) else node.material_override
		copy.transform = node.global_transform
		viewport.add_child(copy)
		# seabeds and sky shells would stretch the picture far past the land
		if max(box.size.x, box.size.z) < 800.0:
			bounds = box if bounds == null else bounds.merge(box)
	if bounds == null:
		viewport.free()
		busy = false
		cache[name] = {"texture": null, "area": Rect2(), "back": back, "look": look}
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
	cache[name] = {"texture": texture, "back": back, "look": look, "area": Rect2(middle.x - side * 0.5, middle.z - side * 0.5, side, side)}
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
	draw_colored_polygon(arrow, Color(0.8, 1.0, 1.0))
	arrow.append(arrow[0])
	draw_polyline(arrow, Color("0f1f2e"), 2.0, true)
	draw_rect(Rect2(Vector2(1.5, 1.5), rect_size - Vector2(3, 3)), Color("0f1f2e"), false, 6.0)
	draw_rect(Rect2(Vector2(1.5, 1.5), rect_size - Vector2(3, 3)), BORDER, false, 3.0)
