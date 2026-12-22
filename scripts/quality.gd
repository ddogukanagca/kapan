extends Node
## Grafik kalitesini haritaya uygular.


func _ready() -> void:
	add_to_group("harita")
	quality(Ayar.kalite)


func quality(k: int) -> void:
	var w: Node3D = get_parent().world
	w.env.ssao_enabled = k > 1 and not OS.has_feature("web")
	w.env.glow_enabled = k > 0
	# tarayıcıda parlama kapalıyken görüntü daha koyu çıkar
	var gl := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	w.env.tonemap_exposure = (1.4 if k == 0 else 1.15) if gl else (1.35 if k == 0 else 1.16)
	w.sun.shadow_enabled = k > 0
	w.sun.directional_shadow_max_distance = [40.0, 65.0, 130.0][k]
	w.sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if k == 2 else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	get_tree().call_group("cimen", "set_quality", k)
	# Hafif: çalı ve pus yok, yakındaki eşya da sade modelle çizilir
	var low := k == 0
	get_tree().call_group("detay", "set_visible", not low)
	get_tree().call_group("lod0", "set_visible", not low)
	for n in get_tree().get_nodes_in_group("lod1"):
		if not n.has_meta("bas"):
			n.set_meta("bas", n.visibility_range_begin)
		n.visibility_range_begin = 0.0 if low else float(n.get_meta("bas"))

