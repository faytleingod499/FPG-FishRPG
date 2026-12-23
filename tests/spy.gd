# the mod with Steam swapped for a shared dictionary: lobby[id][key] = text
extends "res://mods/FishRPG/main.gd"
var lobby = {}
var me = 0
var names = {1: "Fayt", 2: "Bob", 3: "Vanilla"}
func _find_player():
	return is_instance_valid(player) and is_instance_valid(in_game)
func setup(data, id, node, stub_hud):
	lobby = data
	me = id
	player = node
	hud = stub_hud
	in_game = stub_hud.get_node("main/in_game")
	_build_ui()
func _lobby(): return 99
func _my_id(): return me
func _name_of(id): return names.get(id, "?")
func _write_member(key, text):
	if not lobby.has(me): lobby[me] = {}
	lobby[me][key] = text
func _read_member(id, key):
	return lobby.get(id, {}).get(key, "")
