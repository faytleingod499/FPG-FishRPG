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

func run():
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
	box(Vector3(60, 1, 60), Vector3(0, -0.5, 0), Color("6f8f5f"))
	pa = make_player(1, Vector3(0, 1.0, 0))
	pb = make_player(2, Vector3(1.5, 1.0, 0.5))
	var vanilla = make_player(3, Vector3(-8, 1.0, -8))
	yield(wait(1.0), "timeout")

	var fish = []
	for id in globals.item_data:
		if globals.item_data[id]["file"].category == "fish" and globals.item_data[id]["file"].icon != null:
			fish.append(id)
	fish.sort()
	data.inventory = [{"id": fish[3], "ref": 11, "size": globals.item_data[fish[3]]["file"].average_size, "quality": 0, "tags": []},
		{"id": fish[9], "ref": 12, "size": globals.item_data[fish[9]]["file"].average_size * 1.5, "quality": 1, "tags": []}]

	var Spy = load("res://tests/spy.gd")
	var ha = make_hud()
	var hb = make_hud()
	a = Spy.new()
	b = Spy.new()
	root.add_child(a)
	root.add_child(b)
	a.setup(lobby, 1, pa, ha)
	b.setup(lobby, 2, pb, hb)
	yield(wait(1.0), "timeout")

	ok(a.streams.size() == a.TRACKS.size() and a.streams[0].loop and abs(a.streams[0].get_length() - 39.51) < 0.05, "music loads and loops")
	ok(a.streams.size() == 5 and a.streams[1].loop and abs(a.streams[1].get_length() - 64.66) < 0.05, "second song loads and loops")
	var lengths = [39.51, 64.66, 56.23, 109.66, 54.52]
	var right = a.streams.size() == 5
	for i in a.streams.size():
		right = right and a.streams[i].loop and abs(a.streams[i].get_length() - lengths[i]) < 0.05
		right = right and abs(a.streams[i].loop_offset - (3.38 if i == 3 else 0.0)) < 0.001
	ok(right, "all five songs load, loop, and only the fourth has an intro")
	var heard = []
	for id in [10, 11]:
		a.battle_id = id
		a._start_music()
		heard.append(a.music.stream)
	ok(heard[0] != heard[1], "the battle number picks the song")
	var picked = {}
	for id in range(100, 105):
		a.battle_id = id
		a._start_music()
		picked[a.music.stream] = true
	ok(picked.size() == 5, "every song can come up")
	a.music.stop()
	ok(lobby[1].has("fishrpg_s") and lobby[2].has("fishrpg_s"), "both publish stats")

	var camera = Camera.new()
	stage.add_child(camera)
	camera.global_transform.origin = Vector3(0, 4, 10)
	camera.look_at(Vector3(0, 1, 0), Vector3.UP)
	camera.current = true
	pa.camera = camera
	yield(self, "idle_frame")
	ok(a._player_at(camera.unproject_position(pb.global_transform.origin)) == 2, "clicking on a player finds them")
	ok(a._player_at(Vector2(2, 2)) == 0, "clicking empty space finds nobody")

	a._select(3)
	ok(a.ui.challenge.disabled and "No FishRPG" in a.ui.t_stats.text, "player without the mod: no stats, no challenge")
	ok(a.ui.t_money.text == "$??" and is_instance_valid(a.ui.t_portrait.model), "player without the mod still has a portrait")
	ok(is_instance_valid(a.ui.me_portrait.model) and not a.ui.me_portrait.model.is_in_group("player"), "portrait is not counted as a player")
	var pic = a.ui.me_portrait
	ok(not pic.model.get_node("bobber").visible, "no bobber in the portrait")
	ok(not pic.model.face.get_node("blush").visible, "no blush in the portrait")
	pic.model.get_node("body").transform = Transform()
	pic._aim()
	var bones = pic.model.get_node("body/player_body/Armature/Skeleton")
	var arms = bones.global_transform.xform(bones.get_bone_global_pose(bones.find_bone("arm.r")).origin) - bones.global_transform.xform(bones.get_bone_global_pose(bones.find_bone("arm.l")).origin)
	ok(pic.camera.global_transform.basis.x.dot(arms) < 0.0, "portrait camera stays in front of a turned copy")
	ok(a._money(0) == "$0" and a._money(1234567) == "$1,234,567" and a._money(12650) == "$12,650", "money is written with commas")
	a._select(2)
	a._process(0.0)
	yield(self, "idle_frame")
	a._process(0.0)
	ok(a.ui.me.rect_size == a.ui.target.rect_size and a.ui.me.rect_position.y == a.ui.target.rect_position.y, "the two cards are the same size and level")
	ok(a.ui.ask.visible and a.ui.ask.rect_position.x >= a.ui.target.rect_position.x + a.ui.target.rect_size.x, "battle buttons are a separate box beside their card")
	ok(not a.ui.me_info.visible and not a.ui.t_info.visible, "stats start closed")
	var click = InputEventMouseButton.new()
	click.button_index = BUTTON_RIGHT
	click.pressed = true
	for side in [["me", "me", a.ui.me_info, a.ui.me], ["target", "t", a.ui.t_info, a.ui.target]]:
		a._on_card_input(click, side[0])
		a._process(0.0)
		ok(side[2].visible and "Fish caught" in a.ui[side[1] + "_stats"].text and side[2].rect_position.y + side[2].rect_size.y <= side[3].rect_position.y, side[0] + " card: right click opens stats above it")
		a._on_card_input(click, side[0])
		a._process(0.0)
		ok(not side[2].visible, side[0] + " card: right click again closes them")
	click.button_index = BUTTON_LEFT
	a._on_card_input(click, "me")
	ok(not a.inspect_me, "left click does not inspect")
	ok(a.ui.me.rect_position.x + a.ui.me.rect_size.x < a.ui.target.rect_position.x, "their card sits to the right of mine")
	ok(not a.ui.challenge.disabled and "Fish caught" in a.ui.t_stats.text, "mod player: stats and challenge")

	a._on_challenge()
	yield(wait(0.6), "timeout")
	ok(b.ui.invite.visible and "Fayt challenges" in b.ui.invite_text.text, "Bob sees the challenge")
	b._on_decline()
	yield(wait(0.6), "timeout")
	ok(a.phase == "idle" and not b.ui.invite.visible, "decline ends it")

	a._select(2)
	a._on_challenge()
	yield(wait(0.6), "timeout")
	var challenger_at = pa.global_transform.origin
	b._on_accept()
	yield(wait(1.5), "timeout")
	ok(a.phase == "battle" and b.phase == "battle", "accept starts the battle on both sides")
	var flat = pa.global_transform.origin - pb.global_transform.origin
	flat.y = 0
	ok(abs(flat.length() - 6.0) < 0.1, "players stand 6 apart (%.2f)" % flat.length())
	ok(pa.global_transform.origin.distance_to(challenger_at) < 0.05, "challenger stays put")
	ok((-pa.global_transform.basis.z).dot(-flat.normalized()) > 0.99 and (-pb.global_transform.basis.z).dot(flat.normalized()) > 0.99, "they face each other")
	ok(a.fish_nodes.size() == 2 and b.fish_nodes.size() == 2, "two fish shown to each")
	ok(a.my_fish.id in [fish[3], fish[9]] and a.foe_fish.id == b.my_fish.id and b.foe_fish.id == a.my_fish.id, "fish come from the inventory and agree")
	ok(a.music.playing and b.music.playing, "music plays")
	ok(not a.ui.attack.disabled and b.ui.attack.disabled, "challenger goes first")

	ok(pa.locked and pb.locked and pa.interact_prevention, "no moving or interacting during a battle")
	b._on_attack()
	ok(b.my_attacks == 0, "cannot attack out of turn")
	a._on_attack()
	ok(a.ui.b_text.text == a._attack_line(a.my_fish, a.foe_fish, 1, a._my_id(), ""), "attack line shown to the attacker")
	var salmon = {"id": "fish_lake_salmon", "size": 50.0, "quality": 0}
	var boot = {"id": "wtrash_boot", "size": 20.0, "quality": 0}
	var shark = {"id": "fish_ocean_greatwhiteshark", "size": 300.0, "quality": 0}
	var manta = {"id": "fish_ocean_manta_ray", "size": 300.0, "quality": 0}
	ok("trash is suffocating" in a._attack_line(boot, salmon, 1, 1, ""), "trash has its own line")
	ok("bigger boat" in a._attack_line(salmon, shark, 1, 1, ""), "attacking a shark")
	ok("Steve Irwin" in a._attack_line(salmon, manta, 1, 1, ""), "attacking a manta")
	var coins = {"id": "luck_moneybag", "size": 20.0, "quality": 0}
	ok("Batman" in a._attack_line(coins, shark, 1, 1, "") and a._is_fish("luck_moneybag"), "the coin bag")
	ok(a._attack_line(coins, salmon, 1, 1, "Bob").count("Bob") == 2, "the coin bag, seen by the opponent")
	var casing = {"id": "mdl_casing", "size": 20.0, "quality": 0}
	ok("trash is suffocating" in a._attack_line(casing, salmon, 1, 1, ""), "metal detector finds are trash")
	var snail = {"id": "fish_lake_snail", "size": 10.0, "quality": 0}
	ok("skipped its turn" in a._attack_line(snail, shark, 1, 1, "") and root.get_node("Globals").item_data.has(snail.id), "the snail")
	var seen = {}
	for turn in 20:
		seen[a._attack_line(salmon, salmon, turn, 1, "")] = true
	ok(seen.size() == 2, "otherwise one of two lines, at random")
	var every = true
	for id in a.SHARKS + a.RAYS + ["wtrash_boot"]:
		every = every and root.get_node("Globals").item_data.has(id)
	ok(every, "all the fish named in the lines exist")
	var sk = pa.skeleton
	var arm = sk.find_bone("arm.r")
	var elbow = sk.find_bone("elbow.r")
	var foot = sk.find_bone("foot.r")
	var idle_foot = sk.get_bone_global_pose_no_override(foot).origin
	yield(wait(0.5), "timeout")
	var ahead = -pa.global_transform.basis.z
	var reach = sk.global_transform.basis.xform(sk.get_bone_global_pose(elbow).origin - sk.get_bone_global_pose(arm).origin).normalized()
	ok(reach.dot(ahead) > 0.9, "attacker points at the opponent (%.2f)" % reach.dot(ahead))
	ok(sk.global_transform.basis.xform(sk.get_bone_global_pose(foot).origin - idle_foot).dot(ahead) > 0.05, "and steps forward with one leg")
	yield(wait(0.6), "timeout")
	ok(b.ui.b_text.text == b._attack_line(b.foe_fish, b.my_fish, 1, b.foe_id, "Fayt"), "and to the opponent")
	ok(b.ui.attack.disabled, "short pause before the reply")
	yield(wait(2.2), "timeout")
	ok(not b.ui.attack.disabled and a.ui.attack.disabled, "turn passes to Bob")
	b._on_attack()
	yield(wait(2.8), "timeout")
	ok(a.ui.b_text.text.begins_with("Bob") and not a.ui.attack.disabled, "and back to Fayt")

	ok(not a.ui.new_fish.disabled and b.ui.new_fish.disabled, "New Fish on your own turn only")
	var before = a.my_fish
	var turns = a.my_attacks
	a._on_new_fish()
	ok(not a._same_fish(before, a.my_fish) and a.my_attacks == turns and "send out your" in a.ui.b_text.text, "swaps the fish without using the turn")
	ok(a.fish_nodes.size() == 2 and a._fish_name(a.my_fish) in a.ui.b_title.text, "the new fish is shown")
	yield(wait(3.5), "timeout")
	ok(b._same_fish(b.foe_fish, a.my_fish) and "sends out" in b.ui.b_text.text, "the opponent sees the swap")
	ok(not a.ui.attack.disabled and b.ui.attack.disabled, "still Fayt's turn")

	var held = pb.global_transform.origin
	pb.global_transform.origin += Vector3(0.3, 0, 0.3)
	yield(self, "idle_frame")
	yield(self, "idle_frame")
	ok(pb.global_transform.origin.distance_to(held) < 0.05, "pinned on the spot during battle")

	b._on_run()
	yield(wait(1.6), "timeout")
	ok(a.phase == "idle" and b.phase == "idle" and not a.ui.battle.visible, "run away ends it for both")
	ok(not pa.locked and not pb.locked and not pa.interact_prevention, "movement comes back after the battle")
	var still = pa.skeleton.find_bone("arm.r")
	ok(pa.skeleton.get_bone_global_pose(still).origin.distance_to(pa.skeleton.get_bone_global_pose_no_override(still).origin) < 0.01, "and the pose is gone")
	ok(a.fish_nodes.empty() and not a.music.playing and not b.music.playing, "fish and music are gone")

	ok(a._decode("garbage").empty() and a._decode("1|in|1|5|0|nope|9|0").fish.empty(), "bad data ignored")
	ok(a._decode("1|in|1|5|0|%s|999999999|77" % fish[3]).fish.size <= globals.item_data[fish[3]]["file"].average_size * 6.0, "fish size clamped")

	pb.sitting = true
	a._select(2)
	a._on_challenge()
	yield(wait(0.6), "timeout")
	var seat = pb.global_transform.origin
	b._on_accept()
	ok(b.phase == "idle" and b.ui.invite.visible and pb.global_transform.origin.distance_to(seat) < 0.05, "no accepting while sitting, invite stays")
	pb.sitting = false
	b._on_accept()
	yield(wait(1.0), "timeout")
	ok(a.phase == "battle" and b.phase == "battle", "standing up lets them accept")
	pb.global_transform.origin += Vector3(4, 0, 0)
	var moved = pb.global_transform.origin
	yield(wait(1.0), "timeout")
	ok(a.phase == "idle" and b.phase == "idle" and abs(pb.global_transform.origin.x - moved.x) < 0.05, "being teleported ends the battle")

	a._select(2)
	a._on_challenge()
	yield(wait(0.6), "timeout")
	b._on_accept()
	yield(wait(1.0), "timeout")
	pa.sitting = true
	yield(wait(1.0), "timeout")
	ok(a.phase == "idle" and b.phase == "idle", "sitting down ends the battle")
	pa.sitting = false

	a._select(2)
	a._on_challenge()
	yield(wait(0.6), "timeout")
	b._on_accept()
	yield(wait(1.0), "timeout")
	pb.free()
	yield(wait(0.6), "timeout")
	ok(a.phase == "idle", "opponent leaving ends the battle")

	print("SUMMARY %d passed, %d failed" % [passes, fails])
	quit()
