extends RefCounted

const GROUP := "shen_tool_windows"


static func configure(window: Window) -> void:
	window.exclusive = false
	window.add_to_group(GROUP)


static func open(window: Window, minimum := Vector2i.ZERO, fallback_ratio := 0.75) -> void:
	configure(window)
	if window.visible:
		window.grab_focus()
		return
	var positioned := window.has_meta("tool_window_positioned")
	var location := window.position
	if minimum == Vector2i.ZERO:
		window.popup_centered()
	else:
		window.popup_centered_clamped(minimum, fallback_ratio)
	if not positioned:
		location = window.position
		for other in window.get_tree().get_nodes_in_group(GROUP):
			if other != window and other.visible:
				location = other.position + Vector2i(36, 36)
	var area := Rect2i(Vector2i.ZERO, Vector2i(window.get_tree().root.get_visible_rect().size))
	if not window.is_embedded():
		area = DisplayServer.screen_get_usable_rect(window.current_screen)
	var first := area.position + Vector2i(8, 32)
	var last := (area.end - window.size - Vector2i(8, 8)).max(first)
	window.position = Vector2i(clampi(location.x, first.x, last.x), clampi(location.y, first.y, last.y))
	window.set_meta("tool_window_positioned", true)
	window.grab_focus()
