extends Node
# FishRPG: an MMORPG style screen layout, a target frame for players you click,
# and a joke turn based "fish battle". Players with the mod talk through their
# own Steam lobby member data, so players without it see nothing unusual.

const VERSION = "1.8.3"
const KEY_STATS = "fishrpg_s"
const KEY_BATTLE = "fishrpg"
const DIR = "res://mods/FishRPG/"
# battle music, each cut to loop; every battle picks one (add new songs here and in pack.gd)
# [file, where the loop goes back to in seconds: anything before that is an intro played once]
const TRACKS = [["battle_music.oggdata", 0.0], ["battle_music_2.oggdata", 0.0],
	["battle_music_3.oggdata", 0.0], ["battle_music_4.oggdata", 3.380], ["battle_music_5.oggdata", 0.0]]
const Portrait = preload("res://mods/FishRPG/portrait.gd")
const Minimap = preload("res://mods/FishRPG/minimap.gd")
const Point = preload("res://mods/FishRPG/point.gd")
const CARD_GAP = 20.0
# further than walking can get you in one frame: something else moved you
const MOVED_DISTANCE = 1.0
const SWAP_PAUSE = 1.0        # no button mashing on New Fish

const SHARKS = ["fish_ocean_greatwhiteshark", "fish_ocean_hammerhead_shark", "fish_lake_bullshark", "fish_ocean_dogfish"]
const RAYS = ["fish_ocean_manta_ray", "fish_ocean_golden_manta_ray", "fish_ocean_stingray"]

const CHAT_SCALE = 0.75
const HOTBAR_SCALE = 0.7
const BATTLE_DISTANCE = 6.0
const BREAK_DISTANCE = 14.0
const ASK_TIME = 20.0
const JOIN_TIME = 10.0
const READ_EVERY = 0.25
const CHECK_EVERY = 3.0
const STATS_EVERY = 5.0
const TURN_PAUSE = 2.0
# the same look as Ether's other mods: see-through navy boxes with a thin cyan edge
const INK = Color(0, 0, 0, 0.35)
const WHITE = Color(1, 1, 1)
const ICE = Color(0.75, 0.95, 1.0)          # headings
const PANEL = Color(0.06, 0.12, 0.18, 0.75)
const EDGE = Color(0.55, 1.0, 1.0, 0.45)
const GOLD = Color(1.0, 0.85, 0.4)

var player = null
var hud = null
var in_game = null

# idle / ask (I challenged) / joined (I accepted, waiting) / battle
var phase = "idle"
var foe_id = 0
var battle_id = 0
var am_challenger = false
var my_attacks = 0
var foe_attacks = 0
var my_fish = {}
var foe_fish = {}
var phase_time = 0.0
var turn_wait = 0.0
var spot = Transform()
var target_id = 0
# which cards have their fishing stats open above them
var inspect_me = false
var inspect_target = false
var invite_id = 0
var invite_bid = 0
var declined = {}

var ui = {}
var point = Point.new()
# the player's own lock flags from before the battle
var held = null
var fish_nodes = []
var music = null
var streams = []
var music_fade = 0.0
var read_timer = 0.0
var check_timer = 0.0
var stats_timer = 0.0
var sent = {}
var sent_lobby = 0


func _ready():
	pause_mode = Node.PAUSE_MODE_PROCESS
	# run after the player and the HUD, so our position and layout win
	process_priority = 100
	randomize()
	music = AudioStreamPlayer.new()
	for track in TRACKS:
		var file = File.new()
		if file.open(DIR + track[0], File.READ) == OK:
			var stream = AudioStreamOGGVorbis.new()
			stream.data = file.get_buffer(file.get_len())
			stream.loop = true
			stream.loop_offset = track[1]
			streams.append(stream)
			file.close()
	if AudioServer.get_bus_index("Music") >= 0:
		music.bus = "Music"
	add_child(music)
	print("[FishRPG] version " + VERSION)


# ---------------------------------------------------------------- Steam (tests override these)

func _lobby():
	if Network.PLAYING_OFFLINE:
		return 0
	return Network.STEAM_LOBBY_ID

func _my_id():
	return Network.STEAM_ID

func _write_member(key, text):
	if Engine.has_singleton("Steam"):
		Engine.get_singleton("Steam").setLobbyMemberData(_lobby(), key, text)

func _read_member(id, key):
	if Engine.has_singleton("Steam"):
		return Engine.get_singleton("Steam").getLobbyMemberData(_lobby(), id, key)
	return ""

func _publish(key, text):
	if _lobby() <= 0 or sent.get(key, null) == text:
		return
	sent[key] = text
	_write_member(key, text)

func _verify():
	# a write made while still joining a lobby is silently lost
	for key in sent:
		if _read_member(_my_id(), key) != sent[key]:
			_write_member(key, sent[key])


# ---------------------------------------------------------------- frame

func _process(delta):
	_process_music(delta)
	if not _find_player():
		held = null
		if phase != "idle":
			_end_battle("", false)
		return

	_layout()
	_update_minimap()
	point.step(delta)

	if sent_lobby != _lobby():
		sent_lobby = _lobby()
		sent = {}
		stats_timer = 0.0

	stats_timer -= delta
	if stats_timer <= 0.0:
		stats_timer = STATS_EVERY
		_publish(KEY_STATS, _my_stats())
		_update_unit_frame()

	check_timer += delta
	if check_timer >= CHECK_EVERY:
		check_timer = 0.0
		_verify()

	phase_time += delta
	if turn_wait > 0.0:
		turn_wait -= delta

	read_timer += delta
	if read_timer >= READ_EVERY:
		read_timer = 0.0
		_read_others()
		_update_target_frame()

	if (phase == "joined" or phase == "battle") and _left_battle():
		_end_battle("You left the battle.", true)
	if phase == "joined" or phase == "battle":
		_hold_position()
		_animate_fish()
	_update_battle_ui()


func _zone_node():
	var world = player.get("world")
	if not is_instance_valid(world) or not is_instance_valid(world.get("map")):
		return null
	return world.map._get_zone(player.current_zone)

func _update_minimap():
	var zone = _zone_node()
	ui.minimap.visible = zone != null
	if zone != null:
		ui.minimap.track(zone, player.global_transform.origin, -player.global_transform.basis.z)
	# the game's notifications use this corner: move them under the map
	var notes = hud.get_node_or_null("notif_popup/Control/VBoxContainer")
	if notes != null:
		notes.margin_top = max(0.0, ui.minimap.rect_position.y + ui.minimap.rect_size.y + 12
			- notes.anchor_top * notes.get_parent().rect_size.y) if ui.minimap.visible else 0.0

func _find_player():
	if is_instance_valid(player) and is_instance_valid(hud) and player.is_inside_tree():
		return is_instance_valid(in_game)
	player = null
	hud = null
	for node in get_tree().get_nodes_in_group("controlled_player"):
		if is_instance_valid(node.hud) and node.hud.has_node("main/in_game"):
			player = node
			hud = node.hud
			in_game = hud.get_node("main/in_game")
			_build_ui()
			stats_timer = 0.0
			return true
	return false


# ---------------------------------------------------------------- layout

func _layout():
	var chat = in_game.get_node_or_null("gamechat")
	if chat:
		chat.rect_pivot_offset = Vector2(0, chat.rect_size.y)
		chat.rect_scale = Vector2(CHAT_SCALE, CHAT_SCALE)
	var bar = in_game.get_node_or_null("hotbar")
	if bar:
		bar.rect_pivot_offset = Vector2(bar.rect_size.x * 0.5, bar.rect_size.y)
		bar.rect_scale = Vector2(HOTBAR_SCALE, HOTBAR_SCALE)
		var box = Rect2()
		var first = true
		for slot in bar.get_children():
			if slot is Control and slot.visible:
				var r = Rect2(slot.rect_position, slot.rect_size)
				box = r if first else box.merge(r)
				first = false
		ui.bar_back.visible = not first
		if not first:
			box = box.grow(10.0)
			var pivot = bar.rect_pivot_offset
			ui.bar_back.rect_position = bar.rect_position + pivot + (box.position - pivot) * HOTBAR_SCALE
			ui.bar_back.rect_size = box.size * HOTBAR_SCALE
	_place_cards()


func _place_cards():
	var bottom = in_game.rect_size.y - 16
	if ui.bar_back.visible:
		bottom = ui.bar_back.rect_position.y - 12
	var middle = in_game.rect_size.x * 0.5
	for card in [ui.me, ui.target, ui.me_info, ui.t_info, ui.ask]:
		card.rect_size = Vector2.ZERO
	ui.me.rect_position = Vector2(middle - CARD_GAP * 0.5 - ui.me.rect_size.x, bottom - ui.me.rect_size.y)
	ui.target.rect_position = Vector2(middle + CARD_GAP * 0.5, bottom - ui.target.rect_size.y)
	# the battle buttons are their own box, beside their card
	ui.ask.visible = ui.target.visible
	ui.ask.rect_position = Vector2(ui.target.rect_position.x + ui.target.rect_size.x + 10,
		ui.target.rect_position.y + (ui.target.rect_size.y - ui.ask.rect_size.y) * 0.5)
	ui.me_info.visible = inspect_me
	ui.t_info.visible = inspect_target and ui.target.visible
	for pair in [[ui.me_info, ui.me], [ui.t_info, ui.target]]:
		pair[0].rect_size = Vector2(pair[1].rect_size.x, 0)
		pair[0].rect_position = Vector2(pair[1].rect_position.x, pair[1].rect_position.y - pair[0].rect_size.y - 8)


func _box(color, border, radius = 10, width = 1, shadow = 0):
	var style = StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(radius)
	style.shadow_color = Color(0, 0, 0, 0.3)
	style.shadow_size = shadow
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 8
	style.content_margin_bottom = 10
	return style

func _panel(name):
	var panel = PanelContainer.new()
	panel.name = "FishRPG" + name
	panel.add_stylebox_override("panel", _box(PANEL, EDGE, 10, 1, 6))
	var rows = VBoxContainer.new()
	rows.name = "rows"
	rows.add_constant_override("separation", 4)
	panel.add_child(rows)
	in_game.add_child(panel)
	return panel

func _label(panel, color = WHITE, centered = false):
	var label = Label.new()
	label.add_color_override("font_color", color)
	if centered:
		label.align = Label.ALIGN_CENTER
	panel.get_node("rows").add_child(label)
	return label

func _bar(panel, color, mirrored = false):
	var bar = ProgressBar.new()
	bar.percent_visible = false
	bar.mouse_filter = Control.MOUSE_FILTER_PASS
	bar.rect_min_size = Vector2(260, 14)
	bar.add_stylebox_override("bg", _box(INK, Color(0.55, 1.0, 1.0, 0.25), 4))
	bar.add_stylebox_override("fg", _box(color, Color(0.8, 1.0, 1.0, 0.5), 4))
	if mirrored:
		# fills from the right; containers reset scale, so it sits in a plain holder
		var holder = Control.new()
		holder.mouse_filter = Control.MOUSE_FILTER_PASS
		panel.add_child(holder)
		holder.add_child(bar)
		# the same height a container would give it (the game's theme makes it taller than 14)
		var size = bar.get_combined_minimum_size()
		holder.rect_min_size = size
		bar.rect_size = size
		bar.rect_pivot_offset = size * 0.5
		bar.rect_scale = Vector2(-1, 1)
	else:
		panel.add_child(bar)
	return bar

func _button(parent, text, method):
	var button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.rect_min_size = Vector2(150, 40)
	button.add_color_override("font_color", WHITE)
	button.add_color_override("font_color_hover", WHITE)
	button.add_color_override("font_color_pressed", WHITE)
	button.add_color_override("font_color_disabled", Color(1, 1, 1, 0.4))
	button.add_stylebox_override("normal", _box(Color(0.2, 0.9, 0.95, 0.16), Color(0.55, 1.0, 1.0, 0.5), 8))
	button.add_stylebox_override("hover", _box(Color(0.3, 1.0, 1.0, 0.30), Color(0.8, 1.0, 1.0, 0.8), 8))
	button.add_stylebox_override("pressed", _box(Color(0.3, 1.0, 1.0, 0.45), Color(0.8, 1.0, 1.0, 0.9), 8))
	button.add_stylebox_override("disabled", _box(Color(0.5, 0.5, 0.5, 0.12), Color(0.7, 0.7, 0.7, 0.25), 8))
	button.connect("pressed", self, method)
	parent.add_child(button)
	return button

func _text(parent, color, mirrored):
	var label = Label.new()
	label.add_color_override("font_color", color)
	label.align = Label.ALIGN_RIGHT if mirrored else Label.ALIGN_LEFT
	parent.add_child(label)
	return label

# portrait, name, level and money, then the bars; the other player's card is its mirror image
func _card(panel, mirrored):
	var card = {}
	var body = HBoxContainer.new()
	body.add_constant_override("separation", 12)
	panel.get_node("rows").add_child(body)
	card.portrait = Portrait.new()
	body.add_child(card.portrait)
	var info = VBoxContainer.new()
	info.add_constant_override("separation", 3)
	body.add_child(info)
	if mirrored:
		body.move_child(card.portrait, 1)
	card.name = _text(info, WHITE, mirrored)
	card.name.clip_text = true
	card.name.rect_min_size = Vector2(260, 0)
	var line = HBoxContainer.new()
	info.add_child(line)
	card.level = _text(line, ICE, mirrored)
	card.money = _text(line, GOLD, not mirrored)
	card.level.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.money.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if mirrored:
		line.move_child(card.money, 0)
	_bar(info, Color(0.85, 0.32, 0.4, 0.9), mirrored).value = 100
	card.xp = _bar(info, Color(0.3, 0.9, 0.95, 0.85), mirrored)
	card.xp_text = _text(info, ICE, mirrored)
	return card

func _row(panel):
	var row = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGN_CENTER
	row.add_constant_override("separation", 10)
	panel.get_node("rows").add_child(row)
	return row

# keeps a panel centred (or left) at a fraction of the screen, growing with its text
func _place(panel, x, y, centered):
	panel.anchor_left = x
	panel.anchor_right = x
	panel.anchor_top = y
	panel.anchor_bottom = y
	if centered:
		panel.grow_horizontal = Control.GROW_DIRECTION_BOTH


func _build_ui():
	for child in in_game.get_children():
		if child.name.begins_with("FishRPG"):
			child.free()
	ui = {}

	var back = Panel.new()
	back.name = "FishRPGBarBack"
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.add_stylebox_override("panel", _box(Color(0.06, 0.12, 0.18, 0.55), EDGE, 12, 1, 6))
	in_game.add_child(back)
	in_game.move_child(back, 0)
	ui.bar_back = back

	ui.minimap = Minimap.new()
	ui.minimap.name = "FishRPGMinimap"
	in_game.add_child(ui.minimap)

	var me = _panel("Me")
	ui.me = me
	var mine = _card(me, false)
	ui.me_portrait = mine.portrait
	ui.me_name = mine.name
	ui.me_level = mine.level
	ui.me_money = mine.money
	ui.me_xp = mine.xp
	ui.me_xp_text = mine.xp_text

	var target = _panel("Target")
	ui.target = target
	var theirs = _card(target, true)
	ui.t_portrait = theirs.portrait
	ui.t_name = theirs.name
	ui.t_level = theirs.level
	ui.t_money = theirs.money
	ui.t_xp = theirs.xp
	ui.t_xp_text = theirs.xp_text
	target.hide()

	me.connect("gui_input", self, "_on_card_input", ["me"])
	target.connect("gui_input", self, "_on_card_input", ["target"])

	var ask = _panel("Ask")
	ui.ask = ask
	ui.challenge = _button(ask.get_node("rows"), "Fish Battle!", "_on_challenge")
	_button(ask.get_node("rows"), "Close", "_on_close_target")
	ask.hide()

	for side in ["me", "t"]:
		var info = _panel("Info_" + side)
		info.connect("gui_input", self, "_on_card_input", ["me" if side == "me" else "target"])
		ui[side + "_info"] = info
		ui[side + "_stats"] = _label(info, WHITE, true)
		ui[side + "_stats"].autowrap = true
		ui[side + "_stats"].rect_min_size = Vector2(360, 0)
		info.hide()

	var invite = _panel("Invite")
	_place(invite, 0.5, 0.36, true)
	ui.invite = invite
	ui.invite_text = _label(invite, WHITE, true)
	var answers = _row(invite)
	_button(answers, "Accept", "_on_accept")
	_button(answers, "Decline", "_on_decline")
	invite.hide()

	var battle = _panel("Battle")
	# at the top, so it never covers the fighters
	_place(battle, 0.5, 0.0, true)
	battle.margin_top = 20
	ui.battle = battle
	ui.b_title = _label(battle, ICE, true)
	ui.b_text = _label(battle, WHITE, true)
	ui.b_text.rect_min_size = Vector2(640, 0)
	ui.b_text.autowrap = true
	ui.b_turn = _label(battle, ICE, true)
	var moves = _row(battle)
	ui.attack = _button(moves, "Attack", "_on_attack")
	ui.new_fish = _button(moves, "New Fish", "_on_new_fish")
	ui.run = _button(moves, "Run away", "_on_run")
	battle.hide()
	_update_unit_frame()


# ---------------------------------------------------------------- stats

func _clean(text):
	return str(text).replace("[", "").replace("]", "").replace("|", "").left(40)

func _name_of(id):
	var found = str(Network._get_username_from_id(id))
	return "A stranger" if found == "null" else _clean(found)

func _title_of(node):
	var id = str(node.cosmetic_data.get("title", ""))
	if Globals.cosmetic_data.has(id):
		return _clean(Globals.cosmetic_data[id]["file"].title)
	return ""

func _is_fish(id):
	return Globals.item_data.has(id) and Globals.item_data[id]["file"].category == "fish"

func _my_stats():
	var species = 0
	var best_id = ""
	var best = 0.0
	for category in PlayerData.journal_logs:
		for id in PlayerData.journal_logs[category]:
			if not _is_fish(id):
				continue
			var entry = PlayerData.journal_logs[category][id]
			if entry.get("count", 0) <= 0:
				continue
			species += 1
			if float(entry.get("record", 0.0)) > best:
				best = float(entry["record"])
				best_id = id
	return "1|%d|%d|%d|%d|%d|%s|%.1f" % [PlayerData.badge_level, PlayerData.badge_xp,
		PlayerData.fish_caught, species, PlayerData.money, best_id, best]

func _decode_stats(text):
	var p = str(text).left(200).split("|")
	if p.size() != 8 or p[0] != "1":
		return {}
	return {"level": int(clamp(int(p[1]), 1, 999)), "caught": int(max(int(p[3]), 0)),
		"xp": int(max(int(p[2]), 0)), "species": int(clamp(int(p[4]), 0, 999)), "money": int(max(int(p[5]), 0)),
		"best_id": p[6] if _is_fish(p[6]) else "", "best": clamp(float(p[7]), 0.0, 999999.0)}

func _money(amount):
	var digits = str(int(abs(amount)))
	var out = ""
	while digits.length() > 3:
		out = "," + digits.right(digits.length() - 3) + out
		digits = digits.left(digits.length() - 3)
	return ("-$" if amount < 0 else "$") + digits + out

func _show_xp(bar, label, level, xp):
	var goal = max(1, PlayerData._get_xp_goal(level))
	bar.max_value = goal
	bar.value = xp
	label.text = "XP %d / %d" % [xp, goal]

func _update_unit_frame():
	if not ui.has("me_name") or not is_instance_valid(player):
		return
	var title = _title_of(player)
	ui.me_name.text = _name_of(_my_id()) + ("  <" + title + ">" if title != "" else "")
	ui.me_level.text = "Level %d" % PlayerData.badge_level
	ui.me_money.text = _money(PlayerData.money)
	_show_xp(ui.me_xp, ui.me_xp_text, PlayerData.badge_level, PlayerData.badge_xp)
	ui.me_portrait.show_look(PlayerData.cosmetics_equipped)
	ui.me_stats.text = _stats_text(_decode_stats(_my_stats()))

func _stats_text(stats):
	var text = "Fish caught: %d    Species: %d" % [stats.caught, stats.species]
	if stats.best_id != "":
		text += "\nBiggest catch: %s (%.1f cm)" % [Globals.item_data[stats.best_id]["file"].item_name, stats.best]
	return text

# right click a card to inspect it, right click again (the card or the stats) to close
func _on_card_input(event, side):
	if not (event is InputEventMouseButton and event.pressed and event.button_index == BUTTON_RIGHT):
		return
	if side == "me":
		inspect_me = not inspect_me
		if inspect_me:
			_update_unit_frame()
	else:
		inspect_target = not inspect_target


# ---------------------------------------------------------------- other players and clicking

func _others():
	var found = {}
	for node in get_tree().get_nodes_in_group("player"):
		if node == player or node.dead_actor or node.NPC_body or node.owner_id == _my_id():
			continue
		if PlayerData.players_hidden.has(node.owner_id):
			continue
		found[node.owner_id] = node
	return found

func _mouse_pos():
	var views = get_tree().get_nodes_in_group("world_viewport")
	if views.empty():
		return get_viewport().get_mouse_position()
	return views[0].get_mouse_position() / Globals.pixelize_amount

# the player whose on screen outline holds the point, closest to the camera first
func _player_at(point):
	var camera = player.camera
	var best = 0
	var best_distance = INF
	var others = _others()
	for id in others:
		var node = others[id]
		var size = max(node.scale.y, 0.2)
		var origin = node.global_transform.origin
		var top = origin + Vector3(0, 1.4 * size, 0)
		var bottom = origin - Vector3(0, 1.0 * size, 0)
		if camera.is_position_behind(origin):
			continue
		var a = camera.unproject_position(top)
		var b = camera.unproject_position(bottom)
		var height = abs(b.y - a.y)
		var rect = Rect2((a.x + b.x) * 0.5 - height * 0.3, min(a.y, b.y), height * 0.6, height)
		var distance = camera.global_transform.origin.distance_to(origin)
		if rect.has_point(point) and distance < best_distance:
			best = id
			best_distance = distance
	return best

func _unhandled_input(event):
	if not (event is InputEventMouseButton and event.pressed and event.button_index == BUTTON_LEFT):
		return
	if not is_instance_valid(player) or not is_instance_valid(hud):
		return
	if phase != "idle" or hud.menu != 0 or hud.using_chat or not hud.popups.empty() or hud.hud_hidden:
		return
	var id = _player_at(_mouse_pos())
	if id != 0:
		_select(id)

func _select(id):
	if id != target_id:
		inspect_target = false
	target_id = id
	ui.target.show()
	_update_target_frame()

func _on_close_target():
	target_id = 0
	inspect_target = false
	ui.target.hide()
	ui.ask.hide()
	ui.t_info.hide()

func _update_target_frame():
	if target_id == 0 or not ui.has("target"):
		return
	var others = _others()
	if not others.has(target_id) or phase == "joined" or phase == "battle":
		_on_close_target()
		return
	var title = _title_of(others[target_id])
	ui.t_name.text = _name_of(target_id) + ("  <" + title + ">" if title != "" else "")
	ui.t_portrait.show_look(others[target_id].cosmetic_data)
	var stats = _decode_stats(_read_member(target_id, KEY_STATS))
	if stats.empty():
		ui.t_level.text = "Level ??"
		ui.t_money.text = "$??"
		ui.t_xp.value = 0
		ui.t_xp_text.text = "XP ??"
		ui.t_stats.text = "No FishRPG mod: stats unknown"
		ui.challenge.disabled = true
		ui.challenge.text = "Fish Battle!"
		return
	ui.t_level.text = "Level %d" % stats.level
	ui.t_money.text = _money(stats.money)
	_show_xp(ui.t_xp, ui.t_xp_text, stats.level, stats.xp)
	ui.t_stats.text = _stats_text(stats)
	ui.challenge.disabled = phase != "idle"
	ui.challenge.text = "Waiting..." if phase == "ask" and foe_id == target_id else "Fish Battle!"


# ---------------------------------------------------------------- battle protocol
# 1|verb|other player id|battle id|attacks|fish id|size|quality

func _state_text(verb, to, bid, attacks = 0, fish = {}):
	return "1|%s|%d|%d|%d|%s|%.2f|%d" % [verb, to, bid, attacks,
		fish.get("id", ""), fish.get("size", 0.0), fish.get("quality", 0)]

func _decode(text):
	var p = str(text).left(200).split("|")
	if p.size() != 8 or p[0] != "1" or not p[1] in ["ask", "in", "no", "idle"]:
		return {}
	var fish = {}
	if _is_fish(p[5]):
		var average = max(0.01, float(Globals.item_data[p[5]]["file"].average_size))
		var quality = int(p[7])
		fish = {"id": p[5], "size": clamp(float(p[6]), 0.01, average * 6.0),
			"quality": quality if PlayerData.QUALITY_DATA.has(quality) else 0}
	return {"verb": p[1], "to": int(p[2]), "bid": int(p[3]), "attacks": int(clamp(int(p[4]), 0, 100000)), "fish": fish}

func _pick_fish():
	var fish = []
	for item in PlayerData.inventory:
		if _is_fish(item.get("id", "")):
			fish.append(item)
	if fish.empty():
		return {}
	var item = fish[randi() % fish.size()]
	return {"id": item["id"], "size": float(item["size"]), "quality": int(item["quality"])}

func _fish_name(fish):
	if fish.empty():
		return "imaginary fish"
	return str(Globals.item_data[fish.id]["file"].item_name)

# water trash and metal detector finds; the diamond is treasure
func _is_trash(fish):
	if fish.empty() or fish.id == "wtrash_diamond":
		return false
	return str(Globals.item_data[fish.id]["file"].loot_table) in ["water_trash", "metal"]

# What Attack does. Both players work this out for themselves, so it may only depend
# on things both know. "who" is the attacker's name, or "" for your own attack.
func _attack_line(attacker, defender, turn, attacker_id, who):
	var line
	if _is_trash(attacker):
		line = "Oh no! The trash is suffocating the fish! Or it would be if the fish wasn't already on land."
	elif not attacker.empty() and attacker.id == "luck_moneybag":
		line = "You attacked with the power of money. Congrats, you're Batman!"
		if who != "":
			return "%s attacked with the power of money. Congrats, %s is Batman!" % [who, who]
	elif not attacker.empty() and attacker.id == "fish_lake_snail":
		line = "The snail tries to attack, but it's so slow it skipped its turn!"
	elif not defender.empty() and SHARKS.has(defender.id):
		line = "The attack failed, you might need to get a bigger boat."
	elif not defender.empty() and RAYS.has(defender.id):
		line = "Did you learn nothing from Steve Irwin?"
	elif ("%d/%d/%d" % [battle_id, turn, attacker_id]).hash() % 2 == 0:
		line = "You did 4096 damage! Sadly that was one over the bit boundary and it overflowed back to 0."
		if who != "":
			return line.replace("You did", who + " did")
	elif who == "":
		return "Your %s doesn't react to your command because fish can't speak English." % _fish_name(attacker)
	else:
		return "%s's %s doesn't react to %s's command because fish can't speak English." % [who, _fish_name(attacker), who]
	return line if who == "" else "%s attacks! %s" % [who, line]

func _set_phase(next):
	phase = next
	phase_time = 0.0

func _on_challenge():
	if phase != "idle" or not _others().has(target_id):
		return
	if player.sitting:
		PlayerData._send_notification("stand up before you start a fish battle")
		return
	foe_id = target_id
	battle_id = 1 + randi() % 1000000000
	am_challenger = true
	_set_phase("ask")
	_publish(KEY_BATTLE, _state_text("ask", foe_id, battle_id))
	PlayerData._send_notification("you challenged " + _name_of(foe_id) + " to a fish battle")
	_update_target_frame()

func _on_accept():
	if (phase != "idle" and phase != "ask") or not _others().has(invite_id):
		ui.invite.hide()
		return
	if player.sitting:
		# the invitation stays up, so they can stand and accept
		PlayerData._send_notification("stand up to accept the fish battle")
		return
	foe_id = invite_id
	battle_id = invite_bid
	am_challenger = false
	ui.invite.hide()
	_on_close_target()
	_take_position(_find_spot(_others()[foe_id]), _others()[foe_id])
	my_attacks = 0
	my_fish = _pick_fish()
	_set_phase("joined")
	_publish(KEY_BATTLE, _state_text("in", foe_id, battle_id, 0, my_fish))

func _on_decline():
	ui.invite.hide()
	declined[invite_bid] = true
	if phase == "idle":
		_publish(KEY_BATTLE, _state_text("no", invite_id, invite_bid))

func _on_attack():
	if phase != "battle" or not _my_turn() or turn_wait > 0.0:
		return
	my_attacks += 1
	turn_wait = TURN_PAUSE
	point.start(player)
	_publish(KEY_BATTLE, _state_text("in", foe_id, battle_id, my_attacks, my_fish))
	ui.b_text.text = _attack_line(my_fish, foe_fish, my_attacks, _my_id(), "")

func _on_run():
	_end_battle("You ran away.", true)

func _my_turn():
	if am_challenger:
		return my_attacks == foe_attacks
	return foe_attacks > my_attacks


func _read_others():
	var others = _others()
	if phase == "idle" or phase == "ask":
		_read_invites(others)
	if phase == "idle":
		return
	if not others.has(foe_id):
		_end_battle("Your opponent left.", true)
		return
	var state = _decode(_read_member(foe_id, KEY_BATTLE))
	var mine = not state.empty() and state.bid == battle_id and state.to == _my_id()

	if phase == "ask":
		if mine and state.verb == "in" and player.sitting:
			_end_battle("You sat down, so the battle was called off.", true)
		elif mine and state.verb == "in":
			foe_fish = state.fish
			my_fish = _pick_fish()
			my_attacks = 0
			_take_position(player.global_transform.origin, others[foe_id])
			_publish(KEY_BATTLE, _state_text("in", foe_id, battle_id, 0, my_fish))
			_on_close_target()
			_start_battle()
		elif mine and state.verb == "no":
			_end_battle(_name_of(foe_id) + " declined.", true)
		elif phase_time > ASK_TIME:
			_end_battle(_name_of(foe_id) + " didn't answer.", true)
	elif phase == "joined":
		if mine and state.verb == "in":
			foe_fish = state.fish
			_start_battle()
		elif phase_time > JOIN_TIME:
			_end_battle("The battle didn't start.", true)
	elif phase == "battle":
		if not mine or state.verb != "in":
			_end_battle(_name_of(foe_id) + " ran away.", true)
			return
		elif player.global_transform.origin.distance_to(others[foe_id].global_transform.origin) > BREAK_DISTANCE and phase_time > 5.0:
			_end_battle("You got separated.", true)
			return
		# a swap comes first: an attack read at the same time was made with the new fish
		if not state.fish.empty() and not _same_fish(state.fish, foe_fish):
			var old = foe_fish
			foe_fish = state.fish
			_update_title()
			ui.b_text.text = "%s calls back the %s and sends out a %s!" % [_name_of(foe_id), _fish_name(old), _fish_name(foe_fish)]
			_redraw_fish()
		if state.attacks > foe_attacks:
			foe_attacks = state.attacks
			turn_wait = TURN_PAUSE
			point.start(others[foe_id])
			var who = _name_of(foe_id)
			ui.b_text.text = _attack_line(foe_fish, my_fish, foe_attacks, foe_id, who)

func _read_invites(others):
	for id in others:
		var state = _decode(_read_member(id, KEY_BATTLE))
		if state.empty() or state.verb != "ask" or state.to != _my_id() or declined.has(state.bid):
			continue
		if PlayerData.players_muted.has(id):
			continue
		# two people challenging each other: the lower id's challenge wins
		if phase == "ask" and (id != foe_id or id > _my_id()):
			continue
		if not ui.invite.visible:
			invite_id = id
			invite_bid = state.bid
			ui.invite_text.text = _name_of(id) + " challenges you to a FISH BATTLE!"
			ui.invite.show()
		return
	ui.invite.hide()


func _start_battle():
	_set_phase("battle")
	foe_attacks = 0
	turn_wait = 0.0
	_update_title()
	ui.b_text.text = "A wild fisher appears! You send out your %s." % _fish_name(my_fish)
	_show_fish()
	_start_music()

func _update_title():
	ui.b_title.text = "FISH BATTLE:  your %s  vs  %s's %s" % [_fish_name(my_fish), _name_of(foe_id), _fish_name(foe_fish)]

func _redraw_fish():
	_clear_fish()
	_show_fish()

func _clear_fish():
	for entry in fish_nodes:
		if is_instance_valid(entry.node):
			entry.node.queue_free()
	fish_nodes = []

func _same_fish(a, b):
	if a.empty() or b.empty():
		return a.empty() and b.empty()
	# sizes come back from the other player rounded
	return a.id == b.id and int(a.quality) == int(b.quality) and abs(a.size - b.size) < 0.1

# something else from the inventory to send out, or nothing
func _other_fish(current):
	var fish = []
	for item in PlayerData.inventory:
		if not _is_fish(item.get("id", "")):
			continue
		var next = {"id": item["id"], "size": float(item["size"]), "quality": int(item["quality"])}
		if not _same_fish(next, current):
			fish.append(next)
	if fish.empty():
		return {}
	return fish[randi() % fish.size()]

# swapping doesn't use up the turn
func _on_new_fish():
	if phase != "battle" or not _my_turn() or turn_wait > 0.0:
		return
	var next = _other_fish(my_fish)
	if next.empty():
		return
	var old = my_fish
	my_fish = next
	turn_wait = SWAP_PAUSE
	_publish(KEY_BATTLE, _state_text("in", foe_id, battle_id, my_attacks, my_fish))
	_update_title()
	ui.b_text.text = "You call back your %s and send out your %s!" % [_fish_name(old), _fish_name(my_fish)]
	_redraw_fish()

func _end_battle(message, tell):
	var was_fighting = phase == "battle" or phase == "joined"
	_set_phase("idle")
	foe_id = 0
	my_attacks = 0
	foe_attacks = 0
	if tell:
		_publish(KEY_BATTLE, _state_text("idle", 0, battle_id))
	_clear_fish()
	_release_position()
	point.stop()
	if was_fighting and music.playing:
		music_fade = 1.0
	if ui.has("battle") and is_instance_valid(ui.battle):
		ui.battle.hide()
	if message != "":
		PlayerData._send_notification(message)

func _update_battle_ui():
	if not ui.has("battle"):
		return
	ui.battle.visible = phase == "battle"
	if phase != "battle":
		return
	var ready = _my_turn() and turn_wait <= 0.0
	ui.attack.disabled = not ready
	ui.new_fish.disabled = not ready or _other_fish(my_fish).empty()
	ui.b_turn.text = "Your turn!" if _my_turn() else _name_of(foe_id) + "'s turn..."


# ---------------------------------------------------------------- the arena

# a clear bit of floor BATTLE_DISTANCE from the challenger, as near our side as possible
func _find_spot(foe):
	var from = foe.global_transform.origin
	var mine = player.global_transform.origin
	var direction = mine - from
	direction.y = 0
	direction = direction.normalized() if direction.length() > 0.1 else Vector3.FORWARD
	var space = player.get_world().direct_space_state
	var exclude = [player, foe]
	var feet = from.y - max(foe.scale.y, 0.2)
	var height = max(player.scale.y, 0.2)
	for angle in [0, 30, -30, 60, -60, 90, -90, 135, -135, 180]:
		var spot_at = from + direction.rotated(Vector3.UP, deg2rad(angle)) * BATTLE_DISTANCE
		var floor_hit = space.intersect_ray(spot_at + Vector3(0, 2.5, 0), spot_at - Vector3(0, 4.0, 0), exclude, player.collision_mask)
		if floor_hit.empty() or abs(floor_hit.position.y - feet) > 1.2:
			continue
		if floor_hit.collider.is_in_group("valid_water"):
			continue
		var wall = space.intersect_ray(from + Vector3(0, 0.3, 0), Vector3(spot_at.x, from.y + 0.3, spot_at.z), exclude, player.collision_mask)
		if not wall.empty():
			continue
		return floor_hit.position + Vector3(0, height + 0.05, 0)
	return mine

func _take_position(at, foe):
	var to_foe = foe.global_transform.origin - at
	to_foe.y = 0
	to_foe = to_foe.normalized() if to_foe.length() > 0.1 else Vector3.FORWARD
	spot = Transform(Basis(), at)
	player.global_transform.origin = at
	player.rotation.y = atan2(-to_foe.x, -to_foe.z)
	# look over our own shoulder, a little from the side
	var back = (-to_foe).rotated(Vector3.UP, deg2rad(40))
	player.cam_base.rotation.y = atan2(back.x, back.z)
	player.camera_zoom = max(player.camera_zoom, 7.0)

# sat down, or teleported or seated by something else: let go instead of dragging them back
func _left_battle():
	var away = player.global_transform.origin - spot.origin
	away.y = 0
	return player.sitting or away.length() > MOVED_DISTANCE

func _hold_position():
	if held == null:
		held = [player.locked, player.interact_prevention]
	# "locked" drops walking, jumping and diving but leaves the camera free
	player.locked = true
	player.interact_prevention = true
	player.mouse_look = false
	player.request_jump = false
	player.diving = false
	player.direction = Vector3.ZERO
	player.velocity = Vector3.ZERO
	player.dive_vec = Vector3.ZERO
	var at = player.global_transform.origin
	at.x = spot.origin.x
	at.z = spot.origin.z
	player.global_transform.origin = at

func _release_position():
	if held == null:
		return
	if is_instance_valid(player):
		player.locked = held[0]
		player.interact_prevention = held[1]
	held = null

func _show_fish():
	var others = _others()
	if not others.has(foe_id):
		return
	var foe = others[foe_id]
	_add_fish(player, foe, my_fish)
	_add_fish(foe, player, foe_fish)

func _add_fish(owner_node, facing, fish):
	if fish.empty():
		return
	var data = Globals.item_data[fish.id]["file"]
	if data.icon == null:
		return
	var sprite = Sprite3D.new()
	sprite.texture = data.icon
	sprite.billboard = SpatialMaterial.BILLBOARD_ENABLED
	sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sprite.shaded = false
	var relative = fish.size / max(0.01, float(data.average_size))
	var height = clamp(0.8 + relative * 0.8, 1.1, 2.2)
	sprite.pixel_size = height / max(1.0, data.icon.get_height())
	if PlayerData.QUALITY_DATA.has(fish.quality):
		sprite.modulate = Color(PlayerData.QUALITY_DATA[fish.quality]["mod"])
	var direction = facing.global_transform.origin - owner_node.global_transform.origin
	direction.y = 0
	var at = owner_node.global_transform.origin + direction.normalized() * 1.6
	at.y = owner_node.global_transform.origin.y - max(owner_node.scale.y, 0.2) + height * 0.5 + 0.1
	player.get_parent().add_child(sprite)
	sprite.global_transform.origin = at
	fish_nodes.append({"node": sprite, "at": at})

func _animate_fish():
	var time = OS.get_ticks_msec() * 0.004
	for i in fish_nodes.size():
		if is_instance_valid(fish_nodes[i].node):
			fish_nodes[i].node.global_transform.origin = fish_nodes[i].at + Vector3(0, abs(sin(time + i * 1.5)) * 0.15, 0)


# ---------------------------------------------------------------- music

func _start_music():
	music_fade = 0.0
	music.volume_db = -4.0
	if streams.empty():
		return
	# the battle id is random and shared, so both fighters hear the same song
	music.stream = streams[battle_id % streams.size()]
	music.play()

func _process_music(delta):
	if music_fade <= 0.0:
		return
	music_fade -= delta
	music.volume_db = -4.0 + linear2db(max(music_fade, 0.001))
	if music_fade <= 0.0:
		music.stop()
