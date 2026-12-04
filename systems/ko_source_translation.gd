# res://systems/ko_source_translation.gd
class_name KoSourceTranslation
extends Translation

## 한국어 원문 문자열을 그대로 키로 쓰는 영어 번역.
## Godot의 Label·Button 등은 표시할 때 자동으로 번역을 거치므로, 코드에 한국어로 적힌
## UI 문구를 고치지 않고도 영어로 바꿔 보여 줄 수 있다.
## - 정확히 같은 문구: 표에서 바로 찾음
## - "%d개 판매" 같은 서식 문구: 원문 서식을 정규식으로 바꿔 실제 표시 문자열과 맞춰 보고,
##   잡아낸 값(아이템 이름 등)도 다시 번역해 영어 서식에 끼워 넣음
## - 여러 줄 문구: 통째로 없으면 줄마다 번역
## 현재 언어가 영어가 아니면 아무것도 돌려주지 않는다(대체 언어로 영어가 쓰이는 것을 막음).

const CSV_PATH: String = "res://resources/i18n/en_from_ko.csv"
const CACHE_LIMIT: int = 4096
const PLACEHOLDER_PATTERN: String = "%[-+0-9.]*[sdfxX]|\\{\\d+\\}"

var _exact: Dictionary = {}
var _patterns: Array = []
var _cache: Dictionary = {}
var _placeholder_re: RegEx = RegEx.create_from_string(PLACEHOLDER_PATTERN)
var _hangul_re: RegEx = RegEx.create_from_string("[가-힣]")

func _init() -> void:
	locale = "en"

## CSV(ko,en)를 읽어 표를 만든다. 읽은 항목 수를 돌려준다.
func load_csv(path: String = CSV_PATH) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return 0
	var count := 0
	var header := true
	while not f.eof_reached():
		var row := f.get_csv_line()
		if header:
			header = false
			continue
		if row.size() < 2 or row[0].is_empty() or row[1].is_empty():
			continue
		add_entry(row[0].c_unescape(), row[1].c_unescape())
		count += 1
	f.close()
	return count

func add_entry(ko: String, en: String) -> void:
	_cache.clear()
	var tokens := _placeholder_re.search_all(ko)
	if tokens.is_empty():
		_exact[ko] = en
		return
	var regex_src := "^"
	var last := 0
	var longest_literal := ""
	for m in tokens:
		var literal := ko.substr(last, m.get_start() - last)
		if literal.length() > longest_literal.length():
			longest_literal = literal
		regex_src += _escape_regex(literal)
		var tok := m.get_string()
		if tok.ends_with("d"):
			regex_src += "(-?[0-9][0-9,]*)"
		elif tok.ends_with("f"):
			regex_src += "(-?[0-9][0-9,]*(?:\\.[0-9]+)?)"
		else:
			regex_src += "(.*?)"
		last = m.get_end()
	var tail := ko.substr(last)
	if tail.length() > longest_literal.length():
		longest_literal = tail
	regex_src += _escape_regex(tail) + "$"
	var re := RegEx.new()
	if re.compile("(?s)" + regex_src.replace("%%", "%")) != OK:
		return
	_patterns.append({"re": re, "en": en, "needle": longest_literal.replace("%%", "%")})

func entry_count() -> int:
	return _exact.size() + _patterns.size()

func _get_message(src_message: StringName, _context: StringName) -> StringName:
	if not TranslationServer.get_locale().begins_with("en"):
		return &""
	var s := String(src_message)
	var out := translate_text(s)
	return StringName(out) if out != s else &""

## 영어 번역을 돌려준다. 못 찾으면 원문 그대로.
func translate_text(s: String) -> String:
	if s.is_empty() or _hangul_re.search(s) == null:
		return s
	if _exact.has(s):
		return _exact[s]
	if _cache.has(s):
		return _cache[s]
	var out := _translate_uncached(s)
	if _cache.size() >= CACHE_LIMIT:
		_cache.clear()
	_cache[s] = out
	return out

func _translate_uncached(s: String) -> String:
	for p in _patterns:
		if not String(p["needle"]).is_empty() and not s.contains(p["needle"]):
			continue
		var m: RegExMatch = (p["re"] as RegEx).search(s)
		if m == null:
			continue
		var args: Array[String] = []
		for i in range(1, m.get_group_count() + 1):
			args.append(translate_text(m.get_string(i)))
		return _fill(String(p["en"]), args)
	if s.contains("\n"):
		var lines := s.split("\n")
		var changed := false
		for i in lines.size():
			var t := translate_text(lines[i])
			if t != lines[i]:
				lines[i] = t
				changed = true
		if changed:
			return "\n".join(lines)
	# 앞뒤 공백만 다른 경우
	var stripped := s.strip_edges()
	if stripped != s and _exact.has(stripped):
		return s.replace(stripped, _exact[stripped])
	return s

## 영어 서식에 값을 넣는다. {0}{1} 번호가 있으면 번호대로, 없으면 %s/%d 자리에 차례로.
func _fill(template: String, args: Array[String]) -> String:
	if template.contains("{0}"):
		var out := template
		for i in args.size():
			out = out.replace("{%d}" % i, args[i])
		return out
	var result := ""
	var last := 0
	var idx := 0
	for m in _placeholder_re.search_all(template):
		result += template.substr(last, m.get_start() - last)
		result += args[idx] if idx < args.size() else m.get_string()
		idx += 1
		last = m.get_end()
	result += template.substr(last)
	return result.replace("%%", "%")

static func _escape_regex(text: String) -> String:
	var out := ""
	for ch in text:
		if "\\^$.|?*+()[]{}".contains(ch):
			out += "\\" + ch
		else:
			out += ch
	return out
