extends RefCounted
## Convert iOS display pixels to Godot canvas coordinates.

static func visible_rect(viewport: Viewport) -> Rect2:
	var full := viewport.get_visible_rect()
	if not OS.has_feature("ios"):
		return full
	return ios_rect(full, viewport.get_screen_transform().affine_inverse(), Rect2(DisplayServer.get_display_safe_area()))

static func ios_rect(full: Rect2, screen_to_canvas: Transform2D, screen_safe: Rect2) -> Rect2:
	var usable := full.intersection(screen_to_canvas * screen_safe)
	if usable.has_area() and not usable.is_equal_approx(full):
		return usable
	# Reserve the short edges and home indicator when native insets are absent.
	if full.size.x > full.size.y:
		var sides := Vector2(full.size.x * 0.075, 0)
		return Rect2(full.position + sides, full.size - sides * 2.0 - Vector2(0, full.size.y * 0.035))
	return full

static func fit(control: Control, safe: Rect2, full: Rect2) -> void:
	control.offset_left = safe.position.x - full.position.x
	control.offset_top = safe.position.y - full.position.y
	control.offset_right = safe.end.x - full.end.x
	control.offset_bottom = safe.end.y - full.end.y
