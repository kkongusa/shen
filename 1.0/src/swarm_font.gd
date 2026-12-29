extends RefCounted

# Original 5x7 dot lettering: no font file, raster readback or external asset.
const GLYPHS := {
	"A": "01110/10001/10001/11111/10001/10001/10001",
	"B": "11110/10001/10001/11110/10001/10001/11110",
	"C": "01111/10000/10000/10000/10000/10000/01111",
	"D": "11110/10001/10001/10001/10001/10001/11110",
	"E": "11111/10000/10000/11110/10000/10000/11111",
	"F": "11111/10000/10000/11110/10000/10000/10000",
	"G": "01111/10000/10000/10111/10001/10001/01111",
	"H": "10001/10001/10001/11111/10001/10001/10001",
	"I": "11111/00100/00100/00100/00100/00100/11111",
	"J": "00111/00010/00010/00010/10010/10010/01100",
	"K": "10001/10010/10100/11000/10100/10010/10001",
	"L": "10000/10000/10000/10000/10000/10000/11111",
	"M": "10001/11011/10101/10101/10001/10001/10001",
	"N": "10001/11001/10101/10011/10001/10001/10001",
	"O": "01110/10001/10001/10001/10001/10001/01110",
	"P": "11110/10001/10001/11110/10000/10000/10000",
	"Q": "01110/10001/10001/10001/10101/10010/01101",
	"R": "11110/10001/10001/11110/10100/10010/10001",
	"S": "01111/10000/10000/01110/00001/00001/11110",
	"T": "11111/00100/00100/00100/00100/00100/00100",
	"U": "10001/10001/10001/10001/10001/10001/01110",
	"V": "10001/10001/10001/10001/10001/01010/00100",
	"W": "10001/10001/10001/10101/10101/10101/01010",
	"X": "10001/10001/01010/00100/01010/10001/10001",
	"Y": "10001/10001/01010/00100/00100/00100/00100",
	"Z": "11111/00001/00010/00100/01000/10000/11111",
	"0": "01110/10001/10011/10101/11001/10001/01110",
	"1": "00100/01100/00100/00100/00100/00100/01110",
	"2": "01110/10001/00001/00010/00100/01000/11111",
	"3": "11110/00001/00001/01110/00001/00001/11110",
	"4": "00010/00110/01010/10010/11111/00010/00010",
	"5": "11111/10000/10000/11110/00001/00001/11110",
	"6": "01110/10000/10000/11110/10001/10001/01110",
	"7": "11111/00001/00010/00100/01000/01000/01000",
	"8": "01110/10001/10001/01110/10001/10001/01110",
	"9": "01110/10001/10001/01111/00001/00001/01110",
	" ": "00000/00000/00000/00000/00000/00000/00000",
	"-": "00000/00000/00000/11111/00000/00000/00000",
	".": "00000/00000/00000/00000/00000/00110/00110",
	"!": "00100/00100/00100/00100/00100/00000/00100",
	"?": "01110/10001/00001/00010/00100/00000/00100",
	":": "00000/00110/00110/00000/00110/00110/00000",
	"'": "00100/00100/00000/00000/00000/00000/00000",
}


static func cells(text: String) -> PackedVector2Array:
	var result := PackedVector2Array()
	for index in text.length():
		var rows: PackedStringArray = GLYPHS[text[index]].split("/")
		for y in 7:
			for x in 5:
				if rows[y][x] == "1":
					result.append(Vector2(index * 6 + x, y))
	return result


# Columns and rows of dots needed by a block of centred lines.
static func extent(lines: PackedStringArray) -> Vector2:
	var longest := 1
	for line in lines:
		longest = maxi(longest, line.length())
	return Vector2(longest * 6 - 1, lines.size() * 9 - 2)


static func block(lines: PackedStringArray) -> PackedVector2Array:
	var result := PackedVector2Array()
	var size := extent(lines)
	for row in lines.size():
		var shift := Vector2((size.x - (lines[row].length() * 6 - 1)) * 0.5, row * 9)
		for cell in cells(lines[row]):
			result.append(cell + shift)
	return result


static func cell_size(lines: PackedStringArray, width: float, height: float) -> float:
	var size := extent(lines)
	return minf(width / size.x, height / size.y)


# The caller's own line breaks win; otherwise pick the split giving the largest letters.
static func wrap(text: String, width: float, height: float) -> PackedStringArray:
	var manual := PackedStringArray()
	for line in text.split("\n"):
		if not line.strip_edges().is_empty():
			manual.append(line.strip_edges())
	if manual.size() != 1:
		return manual
	var words := manual[0].split(" ", false)
	var best := manual
	var best_size := cell_size(best, width, height)
	for count in [2, 3, 4]:
		var lines := _balance(words, count)
		# An extra line has to earn its place with visibly larger letters.
		if not lines.is_empty() and cell_size(lines, width, height) > best_size * 1.1:
			best = lines
			best_size = cell_size(lines, width, height)
	return best


# Splits words into exactly `count` lines with the shortest possible longest line.
static func _balance(words: PackedStringArray, count: int) -> PackedStringArray:
	if count == 1:
		return PackedStringArray([" ".join(words)])
	var best := PackedStringArray()
	var best_length := 1000000
	for split in range(1, words.size() - count + 2):
		var rest := _balance(words.slice(split), count - 1)
		if rest.is_empty():
			continue
		var lines := PackedStringArray([" ".join(words.slice(0, split))])
		lines.append_array(rest)
		var longest := 0
		for line in lines:
			longest = maxi(longest, line.length())
		# On a tie, keep the upper line the fuller one.
		if longest <= best_length:
			best = lines
			best_length = longest
	return best


static func unsupported(text: String) -> String:
	var result := ""
	for character in text:
		if character != "\n" and character not in GLYPHS and character not in result:
			result += character
	return result


# Advice on text that is accepted but may read poorly, or will be refused.
static func lint(lines: PackedStringArray, members: int) -> PackedStringArray:
	var result := PackedStringArray()
	var text := "\n".join(lines)
	if not unsupported(text).is_empty():
		result.append("cannot draw: " + unsupported(text))
		return result
	for line in lines:
		if line.length() > 12:
			result.append("'%s' is %d characters; more than 12 per line makes small letters." % [line, line.length()])
	var dots := block(lines).size()
	if dots > members:
		result.append("needs at least %d swarm members (you have %d); shorten it or add members." % [dots, members])
	elif dots * 5 > members * 2:
		result.append("only %.1f members per letter dot, so letters will look thin; shorten it or add members." % (float(members) / dots))
	return result
