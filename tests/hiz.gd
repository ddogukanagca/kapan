extends SceneTree
## Harita kurulumunun adım adım süresi: --script res://tests/hiz.gd


func _initialize() -> void:
	var w: Node3D = load("res://scripts/world.gd").new()
	root.add_child(w)
	w.profile = true
	var t := Time.get_ticks_usec()
	w.build(7)
	print("harita toplam ms ", (Time.get_ticks_usec() - t) / 1000)
	t = Time.get_ticks_usec()
	var n = load("res://scripts/nav.gd").new()
	n.build(w)
	print("bot yolu ms ", (Time.get_ticks_usec() - t) / 1000, " acik kare ", n.open_cells)
	t = Time.get_ticks_usec()
	var i: Node3D = load("res://scripts/island.gd").new()
	root.add_child(i)
	i.build(7, 20)
	print("ada ms ", (Time.get_ticks_usec() - t) / 1000)
	quit()
