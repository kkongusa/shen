extends SceneTree


func _initialize() -> void:
	var library = preload("res://piano_samples.gd").new()
	var error: String = library.load_library()
	if not error.is_empty():
		printerr("FAIL: ", error)
		quit(1)
		return
	for note in range(21, 109):
		for velocity in [1, 80, 81, 127]:
			var sample: Dictionary = library.select(note, velocity)
			if sample.is_empty() or not sample.stream is AudioStreamWAV:
				printerr("FAIL: missing piano sample for note ", note, " velocity ", velocity)
				quit(1)
				return
		if library.select(note, 80).stream == library.select(note, 81).stream:
			printerr("FAIL: piano velocity layers are not distinct for note ", note)
			quit(1)
			return
	print("Piano samples: PASS")
	quit(0)
