extends Node
## Bütün betikleri ve shader'ları derler. Çalıştırma:
## Godot --headless --path kapan res://tests/denetle.tscn


func _ready() -> void:
	var bad := 0
	for d in ["res://scripts/", "res://shaders/"]:
		for f in DirAccess.get_files_at(d):
			if f.ends_with(".gd"):
				var s: GDScript = load(d + f)
				if s == null or not s.can_instantiate():
					bad += 1
					print("BOZUK ", f)
			elif f.ends_with(".gdshader"):
				var sh: Shader = load(d + f)
				sh.get_shader_uniform_list()
	print("DENETIM bitti, bozuk: ", bad)
	get_tree().quit(1 if bad > 0 else 0)
