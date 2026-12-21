extends SceneTree
## Bütün karakterlerin ve silahların görüntüsü: -- <klasör>

const Db := preload("res://scripts/db.gd")
const A := preload("res://scripts/assets.gd")


func _initialize() -> void:
	var out := OS.get_cmdline_user_args()[0]
	var we := WorldEnvironment.new()
	we.environment = Environment.new()
	we.environment.background_mode = Environment.BG_COLOR
	we.environment.background_color = Color("9fc4c0")
	we.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	we.environment.ambient_light_color = Color("c9dce6")
	we.environment.ambient_light_energy = 0.7
	we.environment.ssao_enabled = true
	root.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.6 + PI, 0)
	sun.light_energy = 1.4
	sun.shadow_enabled = true
	root.add_child(sun)
	var fl := MeshInstance3D.new()
	fl.mesh = PlaneMesh.new()
	fl.mesh.size = Vector2(30, 30)
	root.add_child(fl)
	var cam := Camera3D.new()
	cam.fov = 40
	root.add_child(cam)
	cam.current = true
	var rigs := []
	for i in 10:
		var r: Node3D = load("res://scripts/rig.gd").new()
		root.add_child(r)
		r.build(i)
		r.position = Vector3((i % 5 - 2) * 1.35, 0, -(i / 5) * 2.2)
		r.set_weapon(Db.WEAPON_ORDER[i % 7])
		rigs.append(r)
	for mode in 4:
		for k in 40:
			for i in 10:
				match mode:
					0: rigs[i].animate(0.016, Vector3.ZERO, true, false, 0.0, 0.0, 0)
					1: rigs[i].animate(0.016, Vector3(0, 0, -5), true, false, 1.0, 0.1, 0)
					2: rigs[i].animate(0.016, Vector3(2, 0, -5) if i > 4 else Vector3.ZERO, true, i < 5, 1.0 if i < 5 else 0.0, 0.0, 0)
					3: rigs[i].animate(0.016, Vector3(0, 0, -5), false, false, 0.0, 0.0, 2 if i < 5 else 1)
			await process_frame
		if mode == 0:
			cam.look_at_from_position(Vector3(0, 2.0, -9.6), Vector3(0, 0.8, -1.1))
			sun.rotation.y = 0.6 + PI
		elif mode == 3:
			cam.look_at_from_position(Vector3(4, 3.0, 11.6), Vector3(0, 1.8, -1.1))
		else:
			cam.look_at_from_position(Vector3(4.4, 2.6, 6.2), Vector3(0, 0.8, -1.1))
			sun.rotation.y = 0.6
		await process_frame
		await process_frame
		root.get_texture().get_image().save_png("%s/kar%d.png" % [out, mode])
	quit()
