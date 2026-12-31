extends SceneTree

const Chapters = preload("res://show_chapters.gd")

var failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	var config := {
		"playlist": ["/music/opening-song.mid", "/music/second_song.mid", "/music/third.mid"],
		"word_cues": [{"song": 2, "time": 0.0}, {"song": 3, "time": 4.0}],
	}
	check(Chapters.song_title(0, config, ["FIRST|TITLE", "OTHER"]) == "opening song",
		"the intro falls back to the MIDI filename")
	check(Chapters.song_title(1, config, ["FIRST|TITLE", "OTHER"]) == "FIRST TITLE",
		"a start cue supplies the title and joins its lines")
	check(Chapters.song_title(2, config, ["FIRST|TITLE", "OTHER"]) == "third",
		"a later decorative cue is not treated as a song title")
	var result: Dictionary = Chapters.make([
		{"time": 0.0, "title": "Opening"},
		{"time": 9.9, "title": "Song A"},
		{"time": 61.99, "title": "Song B"},
		{"time": 3601.1, "title": "Song C"},
		{"time": 3625.0, "title": "Finale"},
	], 3630.0)
	check(result.get("text", "") == "0:00 Opening / Song A (0:09)\n1:01 Song B\n1:00:01 Song C / Finale (1:00:25)\n",
		"round down, combine close and short final chapters, and format hours")
	check(result.get("warning", "missing") == "", "three valid chapters need no warning")
	result = Chapters.make([{"time": 0.0, "title": "Opening"}, {"time": 11.0, "title": "One"}], 30.0)
	check(result.warning.contains("Fewer than three"), "short lists explain YouTube's chapter requirement")
	check(Chapters.make([{"time": 1.0, "title": "Missing opening"}], 20.0).has("error"),
		"reject a missing 0:00 marker")
	check(Chapters.make([{"time": 0.0, "title": "Opening"}, {"time": 25.0, "title": "Past end"}], 25.0).has("error"),
		"reject markers at the end of the video")
	check(Chapters.make([{"time": 0.0, "title": "Opening"}, {"time": 20.0, "title": "Later"},
		{"time": 10.0, "title": "Earlier"}], 40.0).has("error"), "reject out-of-order markers")
	print("Show chapters: ", "PASS" if failures == 0 else "FAIL")
	quit(1 if failures else 0)
