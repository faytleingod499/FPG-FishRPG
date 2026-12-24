# godot --path <any Godot 3.5 project> -s <abs>/pack.gd   (run from anywhere; set REPO)
extends SceneTree

func _init():
	var repo = OS.get_environment("REPO")
	var packer = PCKPacker.new()
	packer.pck_start(repo + "/package/FishRPG/FishRPG.pck", 32)
	for name in ["main.gd", "portrait.gd", "minimap.gd", "point.gd", "battle_music.oggdata", "battle_music_2.oggdata", "battle_music_3.oggdata", "battle_music_4.oggdata", "battle_music_5.oggdata"]:
		var error = packer.add_file("res://mods/FishRPG/" + name, repo + "/source/mods/FishRPG/" + name)
		if error != OK:
			print("MISSING ", name)
	print("pack result: ", packer.flush(true))
	quit()
