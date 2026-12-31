extends RefCounted


static func song_title(number: int, config: Dictionary, words: Array) -> String:
	var cues: Array = config.get("word_cues", [])
	for i in mini(cues.size(), words.size()):
		if int(cues[i].song) == number + 1 and float(cues[i].time) == 0.0:
			return " ".join(str(words[i]).replace("|", " ").split(" ", false))
	var path: String = config.playlist[number]
	var title := path.get_file().get_basename().replace("_", " ").replace("-", " ").strip_edges()
	return title if not title.is_empty() else "Playlist item %d" % (number + 1)


static func format_time(seconds: int) -> String:
	var hours := seconds / 3600
	var minutes := (seconds % 3600) / 60
	var remainder := seconds % 60
	return "%d:%02d:%02d" % [hours, minutes, remainder] if hours > 0 else "%d:%02d" % [minutes, remainder]


# Merge nearby markers rather than silently dropping songs from YouTube chapters.
static func make(events: Array, duration: float) -> Dictionary:
	var chapters: Array = []
	for event in events:
		var second := maxi(0, floori(float(event.time)))
		var title: String = str(event.title).replace("\n", " ").replace("\r", " ").strip_edges()
		if title.is_empty() or float(second) >= duration:
			return {"error": "Invalid show chapter title or timing."}
		if not chapters.is_empty() and second < int(chapters.back().time):
			return {"error": "Show chapter timings are out of order."}
		if not chapters.is_empty() and second - int(chapters.back().time) < 10:
			chapters.back().title += " / " + title + " (" + format_time(second) + ")"
		else:
			chapters.append({"time": second, "title": title})
	if chapters.is_empty() or int(chapters[0].time) != 0:
		return {"error": "The show chapters do not begin at 0:00."}
	if chapters.size() > 1 and duration - float(chapters.back().time) < 10.0:
		var last: Dictionary = chapters.pop_back()
		chapters.back().title += " / " + last.title + " (" + format_time(int(last.time)) + ")"
	var lines := PackedStringArray()
	for chapter in chapters:
		lines.append(format_time(int(chapter.time)) + " " + chapter.title)
	var warning := ""
	if chapters.size() < 3 or duration < 10.0:
		warning = "Fewer than three chapters of at least 10 seconds are available; YouTube may not show chapter sections."
	return {"text": "\n".join(lines) + "\n", "warning": warning}
