extends StaticBody3D

func _process(_delta: float) -> void:
	var dn := get_node_or_null("../daynight")
	if dn != null and "time_of_day" in dn:
		var is_night: bool = float(dn.time_of_day) > 18.0
		if has_node("OmniLight3D"):
			$OmniLight3D.visible = is_night
		if has_node("OmniLight3D3"):
			$OmniLight3D3.visible = is_night
