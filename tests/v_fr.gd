extends SceneTree
# Two copies of the mod, two real player scenes, one fake lobby. Run inside the decompiled game (tests/run.sh).
var fails = 0
var passes = 0
var lobby = {}
var a
var b
var pa
var pb
var stage

func ok(cond, what):
	if cond:
		passes += 1
		print("ok   " + what)
	else:
		fails += 1
		print("FAIL " + what)

func _init():
	call_deferred("run")

func wait(seconds):
	return create_timer(seconds)

func make_hud():
	var hud = CanvasLayer.new()
	hud.set_script(load("res://tests/stub_hud.gd"))
	var main = Control.new()
	main.name = "main"
	main.anchor_right = 1
	main.anchor_bottom = 1
	main.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(main)
	var in_game = Control.new()
	in_game.name = "in_game"
	in_game.anchor_right = 1
	in_game.anchor_bottom = 1
	in_game.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main.add_child(in_game)
	root.add_child(hud)
	return hud

func make_player(id, at):
	var p = load("res://Scenes/Entities/Player/player.tscn").instance()
	p.controlled = false
	p.owner_id = id
	p.actor_id = 1000 + id
	stage.add_child(p)
	p.global_transform.origin = at
	return p

func box(size, at, color):
	var body = StaticBody.new()
	var shape = CollisionShape.new()
	shape.shape = BoxShape.new()
	shape.shape.extents = size * 0.5
	body.add_child(shape)
	var mesh = MeshInstance.new()
	mesh.mesh = CubeMesh.new()
	mesh.mesh.size = size
	var mat = SpatialMaterial.new()
	mat.albedo_color = color
	mat.flags_unshaded = true
	mesh.material_override = mat
	body.add_child(mesh)
	body.collision_layer = 0x7fffffff
	stage.add_child(body)
	body.global_transform.origin = at
	return body

func real_hud():
	var hud = load("res://Scenes/HUD/playerhud.tscn").instance()
	hud.set_script(load("res://tests/stub_hud.gd"))
	root.add_child(hud)
	for c in hud.get_node("main").get_children():
		if c is CanvasItem and c.name != "in_game": c.visible = false
	for c in hud.get_node("main/in_game").get_children():
		if not c.name in ["gamechat", "hotbar", "HBoxContainer", "bait"] and c is CanvasItem: c.visible = false
	var esc = hud.get_node_or_null("esc_menu")
	if esc: esc.visible = false
	return hud

func shot(name):
	for c in root.get_children():
		if c.name in ["SceneTransition", "DebugScreen", "OptionsMenu", "PopupMessage", "Tooltip"]:
			for d in c.get_children():
				if d is CanvasItem: d.visible = false
			if c is CanvasItem: c.visible = false
	yield(VisualServer, "frame_post_draw")
	var img = root.get_texture().get_data()
	img.flip_y()
	img.save_png("/home/claude/out/" + name)

func dump(n):
	if n.name in ["gamechat", "hotbar"]: print("DUMP ", n.get_path(), " ", n.rect_global_position, n.rect_size, n.visible)
	for c in n.get_children(): dump(c)

func run():
	yield(create_timer(3.5), "timeout")
	OS.window_size = Vector2(1920, 1080)
	var network = root.get_node("Network")
	var data = root.get_node("PlayerData")
	var globals = root.get_node("Globals")
	network.STEAM_LOBBY_ID = 0
	network.PLAYING_OFFLINE = true
	network.OWNED_ACTORS = []
	network.STEAM_ID = 1
	data.cosmetics_equipped = data.FALLBACK_COSM.duplicate(true)
	stage = Spatial.new()
	root.add_child(stage)
	var env = WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("9fd0e0")
	env.environment.ambient_light_color = Color.white
	env.environment.ambient_light_energy = 0.7
	stage.add_child(env)
	var sun = DirectionalLight.new()
	sun.light_energy = 0.5
	sun.rotation_degrees = Vector3(-50, 30, 0)
	stage.add_child(sun)
	box(Vector3(80, 1, 80), Vector3(0, -0.5, 0), Color("7aa362"))
	pa = make_player(1, Vector3(0, 1.0, 0))
	pb = make_player(2, Vector3(3.0, 1.0, -1))
	data.badge_level = 12
	data.badge_xp = 340
	data.fish_caught = 418
	data.money = 12650
	var fish = ["fish_lake_salmon", "fish_lake_catfish"]
	for f in fish:
		if not globals.item_data.has(f): print("missing ", f)
	data.journal_logs = {"lake": {fish[0]: {"count": 4, "record": 91.3, "quality": [0]}, fish[1]: {"count": 1, "record": 60.0, "quality": [0]}}}
	data.inventory = [{"id": fish[0], "ref": 11, "size": globals.item_data[fish[0]]["file"].average_size, "quality": 0, "tags": []}]
	var Spy = load("res://tests/spy.gd")
	yield(create_timer(1.0), "timeout")
	var ha = pa.hud
	network.STEAM_USERNAME = "Fayt"
	var hb = make_hud()
	data.cosmetics_equipped["species"] = "species_cat"
	var look = data.cosmetics_equipped.duplicate(true)
	look["species"] = "species_dog"
	look["primary_color"] = "pcolor_tan"
	if globals.cosmetic_data.has(look["primary_color"]):
		pb._update_cosmetics(look)
	a = Spy.new()
	b = Spy.new()
	root.add_child(a)
	root.add_child(b)
	a.setup(lobby, 1, pa, ha)
	var map = load("res://Scenes/Map/main_map.tscn").instance()
	map.visible = false
	root.add_child(map)
	map.transform.origin = Vector3(0, -500, 0)
	a.test_zone = map.get_node("zones/main_zone")
	a.map_at = Vector3(48.8, -495.3, -57.4)
	b.setup(lobby, 2, pb, hb)
	hb.get_node("main").visible = false
	for p in [pa, pb]:
		p.visible = true
	ha.get_node("main/in_game/gamechat/RichTextLabel").bbcode_text = "[color=#ffd5aa73]Bob[/color]: is that a level 12??\n[color=#ff8fb0c0]Fayt[/color]: fear my salmon"
	var camera = Camera.new()
	stage.add_child(camera)
	camera.fov = 50
	camera.global_transform.origin = Vector3(1, 4, 10)
	camera.look_at(Vector3(1, 1, 0), Vector3.UP)
	camera.current = true
	yield(create_timer(1.5), "timeout")
	a._select(2)
	yield(create_timer(0.8), "timeout")
	yield(shot("layout_target.png"), "completed")
	# a real right click on each card, through the GUI
	for card in [a.ui.me, a.ui.target]:
		var at = root.get_final_transform().xform(card.get_global_rect().position + card.rect_size * Vector2(0.55, 0.7))
		for down in [true, false]:
			var event = InputEventMouseButton.new()
			event.button_index = BUTTON_RIGHT
			event.pressed = down
			event.position = at
			event.global_position = at
			Input.parse_input_event(event)
			yield(create_timer(0.2), "timeout")
	yield(create_timer(0.6), "timeout")
	print("INSPECT ", a.inspect_me, " ", a.inspect_target)
	print("CARDS ", a.ui.me.get_global_rect(), " ", a.ui.target.get_global_rect())
	yield(shot("layout_inspect.png"), "completed")
	a._on_challenge()
	yield(create_timer(0.6), "timeout")
	b._on_accept()
	yield(create_timer(1.2), "timeout")
	print("POS ", pa.global_transform.origin, pb.global_transform.origin)
	var mid = (pa.global_transform.origin + pb.global_transform.origin) * 0.5
	var basis = Basis(Vector3.UP, pa.cam_base.rotation.y)
	camera.global_transform.origin = pa.global_transform.origin + basis.z * 7.0 + Vector3(0, 3.0, 0)
	camera.look_at(mid + Vector3(0, 0.3, 0), Vector3.UP)
	camera.current = true
	a._on_attack()
	yield(create_timer(0.5), "timeout")
	# a side view of the pointing pose
	var side = Camera.new()
	stage.add_child(side)
	side.projection = Camera.PROJECTION_ORTHOGONAL
	side.size = 4.0
	var across = (pb.global_transform.origin - pa.global_transform.origin).cross(Vector3.UP).normalized()
	side.global_transform.origin = pa.global_transform.origin + across * 6.0
	side.look_at(pa.global_transform.origin, Vector3.UP)
	side.current = true
	a._on_attack()
	yield(create_timer(0.1), "timeout")
	a.point.start(pa)
	yield(create_timer(0.6), "timeout")
	yield(shot("point_side.png"), "completed")
	camera.current = true
	yield(shot("layout_battle.png"), "completed")
	quit()
