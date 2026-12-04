extends SceneTree

## 영어 현지화(한국어 원문 기반 번역) 회귀 테스트
## 실행: godot --headless --path . -s tests/test_localization.gd

var _passed: int = 0
var _failed: int = 0

func _assert(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] ", label)
	else:
		_failed += 1
		print("[FAIL] ", label)

func _initialize() -> void:
	print("=== RuinHarvest Localization Tests ===")
	_run.call_deferred()

func _en(s: String) -> String:
	return String(TranslationServer.translate(s))

func _run() -> void:
	var i18n: Node = root.get_node("I18nManager")
	var table = i18n.ko_source_translation
	_assert(table != null and table.entry_count() > 1000, "English table loaded (%d entries)" % (table.entry_count() if table else 0))

	TranslationServer.set_locale("ko")
	_assert(_en("취소") == "취소", "Korean locale keeps Korean text (no English fallback)")

	TranslationServer.set_locale("en")
	_assert(_en("취소") == "Cancel", "exact phrase is translated")
	_assert(_en("탄약: 30 / 30") == "Ammo: 30 / 30", "formatted phrase is translated")
	_assert(_en("[icon:loot] 붕대 x3 획득!") == "[icon:loot] Got Bandage x3!", "item name inside a formatted phrase is translated too")
	_assert(_en("탈출 시간: 04:59") == "Extraction time: 04:59", "zero-padded timer is translated")
	_assert(_en("취소\n확인") == "Cancel\nOK", "multi-line text is translated line by line")
	_assert(_en("[icon:money] 1200 SCR로 부족한 부품 3종을 시장에서 즉시 구매하여 조립했습니다!") == "[icon:money] Bought 3 missing parts on the market for 1200 SCR and assembled!", "numbered placeholders allow reordering")
	_assert(_en("보유 자금: 5,000 SCR") == "Funds: 5,000 SCR", "numbers with thousands separators match")
	_assert(_en("이건 번역표에 없는 문장") == "이건 번역표에 없는 문장", "unknown phrase stays as-is")

	var lbl := Label.new()
	lbl.text = "설정 (Settings)"
	root.add_child(lbl)
	_assert(lbl.atr(lbl.text) == "Settings" and lbl.text == "설정 (Settings)", "Label shows English while its text property stays Korean")
	lbl.queue_free()

	# 모든 서식 번역은 원문과 같은 수의 자리 표시자를 가져야 한다
	var re := RegEx.create_from_string(KoSourceTranslation.PLACEHOLDER_PATTERN)
	var f := FileAccess.open("res://resources/i18n/en_from_ko.csv", FileAccess.READ)
	var mismatched: Array[String] = []
	var header := true
	while not f.eof_reached():
		var row := f.get_csv_line()
		if header or row.size() < 2:
			header = false
			continue
		if re.search_all(row[0]).size() != re.search_all(row[1]).size():
			mismatched.append(row[0])
	_assert(mismatched.is_empty(), "placeholder counts match in every row %s" % [mismatched.slice(0, 5)])

	TranslationServer.set_locale("ko")
	print("=== Localization Test Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)
